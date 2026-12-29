"""Repin _opensuse-sources.nix and the kernel config to one openSUSE Tumbleweed snapshot.

openSUSE KMPs are built for one exact kernel release, so the kernel, every KMP,
systemd-boot and shim are all taken from the same snapshot's primary.xml.

Run from anywhere:
  nix shell nixpkgs#python3 nixpkgs#rpm nixpkgs#cpio nixpkgs#zstd -c python3 update-opensuse.py YYYYMMDD
"""

import base64
import gzip
import hashlib
import io
import lzma
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent
KMPS = {
    "bcachefs": "bcachefs-kmp-default",
}
WANTED = {"kernel-default", "systemd-boot", "shim", *KMPS.values()}
NS = {"c": "http://linux.duke.edu/metadata/common", "r": "http://linux.duke.edu/metadata/repo"}
HTTP_TIMEOUT = 60
SAFE_TOKEN_RE = re.compile(r"^[0-9A-Za-z._+-]+$")
SAFE_HREF_RE = re.compile(r"^[0-9A-Za-z._/+:-]+$")
HEX_RE = re.compile(r"^[0-9a-fA-F]+$")
SUPPORTED_HASHES = {"sha256", "sha512"}


def base(snapshot: str) -> str:
    return f"https://download.opensuse.org/history/{snapshot}/tumbleweed/repo/oss"


def fetch(url: str) -> bytes:
    with urllib.request.urlopen(url, timeout=HTTP_TIMEOUT) as r:
        return r.read()


def validate_token(value: str | None, label: str) -> str:
    if not value or ".." in value or not SAFE_TOKEN_RE.match(value):
        sys.exit(f"unsafe or missing {label}: {value!r}")
    return value


def validate_href(value: str | None) -> str:
    if not value or value.startswith("/") or ".." in Path(value).parts or not SAFE_HREF_RE.match(value):
        sys.exit(f"unsafe or missing href: {value!r}")
    return value


def validate_checksum(kind: str | None, hexdigest: str | None) -> tuple[str, str]:
    if kind not in SUPPORTED_HASHES or not hexdigest or not HEX_RE.match(hexdigest):
        sys.exit(f"unsupported or invalid checksum: {kind!r} {hexdigest!r}")
    return kind, hexdigest.lower()


def verify_checksum(data: bytes, kind: str, expected_hex: str, label: str) -> None:
    actual = hashlib.new(kind, data).hexdigest().lower()
    if actual != expected_hex:
        sys.exit(f"{label}: {kind} mismatch (expected {expected_hex}, got {actual})")


def decompress(data: bytes, href: str) -> bytes:
    if href.endswith(".zst"):
        return subprocess.run(["zstd", "-dc"], input=data, stdout=subprocess.PIPE, check=True).stdout
    if href.endswith(".gz"):
        return gzip.decompress(data)
    if href.endswith(".xz"):
        return lzma.decompress(data)
    return data


def sri(kind: str, hexdigest: str) -> str:
    return f"{kind}-{base64.b64encode(bytes.fromhex(hexdigest)).decode()}"


def packages(snapshot: str) -> dict[str, list[dict]]:
    repomd = ET.fromstring(fetch(f"{base(snapshot)}/repodata/repomd.xml"))
    primary_el = repomd.find("r:data[@type='primary']", NS)
    if primary_el is None:
        sys.exit("repomd.xml: missing primary metadata entry")
    loc_el = primary_el.find("r:location", NS)
    ck_el = primary_el.find("r:checksum", NS)
    if loc_el is None or ck_el is None:
        sys.exit("repomd.xml: missing primary location or checksum")
    href = validate_href(loc_el.get("href"))
    ck_kind, ck_hex = validate_checksum(ck_el.get("type"), (ck_el.text or "").strip())

    raw_primary = fetch(f"{base(snapshot)}/{href}")
    verify_checksum(raw_primary, ck_kind, ck_hex, href)
    primary = decompress(raw_primary, href)

    found: dict[str, list[dict]] = {}
    for _, el in ET.iterparse(io.BytesIO(primary)):
        if el.tag != f"{{{NS['c']}}}package":
            continue
        name = el.findtext("c:name", namespaces=NS)
        if name in WANTED and el.findtext("c:arch", namespaces=NS) == "x86_64":
            v = el.find("c:version", NS)
            ck = el.find("c:checksum", NS)
            loc = el.find("c:location", NS)
            if v is None or ck is None or loc is None:
                sys.exit(f"{name}: malformed package metadata entry")
            ver = validate_token(v.get("ver"), f"{name} ver")
            rel = validate_token(v.get("rel"), f"{name} rel")
            pkg_href = validate_href(loc.get("href"))
            pkg_ck_kind, pkg_ck_hex = validate_checksum(ck.get("type"), (ck.text or "").strip())
            found.setdefault(name, []).append(
                {
                    "ver": ver,
                    "rel": rel,
                    "href": pkg_href,
                    "hash_kind": pkg_ck_kind,
                    "hash_hex": pkg_ck_hex,
                    "hash": sri(pkg_ck_kind, pkg_ck_hex),
                }
            )
        el.clear()
    return found


def only(found: dict[str, list[dict]], name: str, pred=lambda p: True) -> dict:
    matches = [p for p in found.get(name, []) if pred(p)]
    if len(matches) != 1:
        sys.exit(f"{name}: expected exactly one match, found {[(p['ver'], p['rel']) for p in matches]}")
    return matches[0]


def main() -> None:
    if len(sys.argv) != 2 or not (sys.argv[1].isdigit() and len(sys.argv[1]) == 8):
        sys.exit(f"usage: {sys.argv[0]} YYYYMMDD")
    snapshot = sys.argv[1]
    found = packages(snapshot)

    kernel = only(found, "kernel-default")
    krel = validate_token(kernel["rel"].split(".")[0], "kernel release")
    mod_dir = validate_token(f"{kernel['ver']}-{krel}-default", "mod_dir")
    kmps = {
        attr: only(found, name, lambda p: p["ver"].endswith(f"_k{kernel['ver']}_{krel}"))
        for attr, name in KMPS.items()
    }
    sdboot = only(found, "systemd-boot")
    shim = only(found, "shim")

    config_name = f"kernel-{mod_dir}.config"
    target_config = HERE / config_name
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        rpm_bytes = fetch(f"{base(snapshot)}/{kernel['href']}")
        verify_checksum(rpm_bytes, kernel["hash_kind"], kernel["hash_hex"], kernel["href"])
        rpm = tmp_path / "kernel.rpm"
        rpm.write_bytes(rpm_bytes)

        payload = tmp_path / "payload.cpio"
        with payload.open("wb") as out_f:
            subprocess.run(["rpm2cpio", str(rpm)], stdout=out_f, check=True)

        member = f"./usr/lib/modules/{mod_dir}/config"
        with payload.open("rb") as in_f:
            subprocess.run(
                ["cpio", "-idm", "--quiet", "--no-absolute-filenames", "--", member],
                stdin=in_f,
                cwd=tmp_path,
                check=True,
            )

        extracted = tmp_path / "usr" / "lib" / "modules" / mod_dir / "config"
        if not extracted.is_file():
            sys.exit(f"extracted kernel config missing: {extracted}")

        tmp_target = HERE / f".{config_name}.tmp"
        try:
            shutil.copyfile(extracted, tmp_target)
            tmp_target.replace(target_config)
        except Exception:
            tmp_target.unlink(missing_ok=True)
            raise

    def pkg(p: dict, indent: str) -> str:
        return f'{indent}urls = mirrors "{p["href"]}";\n{indent}hash = "{p["hash"]}";\n'

    kmp_text = "".join(
        f'    {attr} = {{\n      version = "{p["ver"].split("_k")[0]}";\n{pkg(p, "      ")}    }};\n'
        for attr, p in kmps.items()
    )
    sources_content = f"""# Pinned openSUSE Tumbleweed packages, all signed by the openSUSE Secure Boot CA.
# Generated by update-opensuse.py; KMPs must match the kernel release exactly.
#
# Tumbleweed's live repo rotates fast, so every package is fetched from the dated
# snapshot under /history first and the live repo second.
let
  snapshot = "{snapshot}";
  mirrors = file: [
    "https://download.opensuse.org/history/${{snapshot}}/tumbleweed/repo/oss/${{file}}"
    "https://download.opensuse.org/tumbleweed/repo/oss/${{file}}"
  ];
in {{
  inherit snapshot;

  kernel = {{
    version = "{kernel["ver"]}";
    modDirVersion = "{mod_dir}";
    configFile = ./{config_name};
    rpm = {{
{pkg(kernel, "      ")}    }};
  }};

  # Out-of-tree modules built and signed by openSUSE for exactly this kernel.
  kmps = {{
{kmp_text}  }};

  systemd-boot = {{
    version = "{sdboot["ver"]}";
{pkg(sdboot, "    ")}  }};

  # Only used to extract the openSUSE Secure Boot CA certificate.
  shim = {{
{pkg(shim, "    ")}  }};
}}
"""
    tmp_sources = HERE / "._opensuse-sources.nix.tmp"
    try:
        tmp_sources.write_text(sources_content)
        tmp_sources.replace(HERE / "_opensuse-sources.nix")
    except Exception:
        tmp_sources.unlink(missing_ok=True)
        raise

    for old in HERE.glob("kernel-*.config"):
        if old != target_config:
            old.unlink()
    print(f"pinned {snapshot}: kernel {mod_dir}, " + ", ".join(f"{a} {p['ver']}" for a, p in kmps.items()))


if __name__ == "__main__":
    main()
