#!/usr/bin/env python3
"""Lint inline # WORKAROUND(...) blocks against WORKAROUNDS.md and check upstream GitHub status."""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path

HEADER_RE = re.compile(r"^\s*#\s*WORKAROUND\(([^)]+)\):\s*(.*)$")
ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]*$")
FIELD_RE = re.compile(r"^\s*#\s*(Upstream|Added|Remove when):\s*(.+?)\s*$")
GITHUB_URL_RE = re.compile(
    r"^https://github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/(issues|pull)/([0-9]+)(?:[/?#].*)?$"
)
MD_LINK_RE = re.compile(r"^\[[^\]]+\]\(([^)]+)\)$")


@dataclass
class InlineWorkaround:
    id: str
    summary: str
    file: str
    line: int
    upstream: str | None
    added: str | None
    remove_when: str | None


@dataclass
class RegistryEntry:
    id: str
    location: str
    upstream: str
    added: str
    remove_when: str
    line: int


def find_repo_root(explicit: str | None) -> Path:
    if explicit:
        return Path(explicit).resolve()
    try:
        out = subprocess.check_output(
            ["git", "rev-parse", "--show-toplevel"],
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        if out:
            return Path(out).resolve()
    except (subprocess.CalledProcessError, FileNotFoundError):
        pass
    return Path.cwd().resolve()


def list_nix_files(repo: Path) -> list[Path]:
    try:
        out = subprocess.check_output(
            [
                "git",
                "-C",
                str(repo),
                "ls-files",
                "--cached",
                "--others",
                "--exclude-standard",
                "*.nix",
            ],
            stderr=subprocess.DEVNULL,
            text=True,
        )
        files = []
        for rel in out.splitlines():
            p = repo / rel
            if p.is_file():
                files.append(p)
        return sorted(set(files))
    except (subprocess.CalledProcessError, FileNotFoundError):
        return sorted(p for p in repo.rglob("*.nix") if ".git" not in p.parts)


def scan_inline_workarounds(repo: Path) -> tuple[list[InlineWorkaround], list[str]]:
    found: list[InlineWorkaround] = []
    errors: list[str] = []

    for path in list_nix_files(repo):
        rel = path.relative_to(repo).as_posix()
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        i = 0
        while i < len(lines):
            m = HEADER_RE.match(lines[i])
            if not m:
                i += 1
                continue

            wid = m.group(1).strip()
            summary = m.group(2).strip()
            start_line = i + 1

            if not ID_RE.match(wid):
                errors.append(
                    f"{rel}:{start_line}: invalid workaround ID '{wid}' (must match [a-z0-9][a-z0-9_-]*)"
                )
            if not summary:
                errors.append(
                    f"{rel}:{start_line}: WORKAROUND({wid}) is missing a summary description"
                )

            fields: dict[str, str] = {}
            j = i + 1
            while j < len(lines) and lines[j].lstrip().startswith("#"):
                if HEADER_RE.match(lines[j]):
                    break
                fm = FIELD_RE.match(lines[j])
                if fm:
                    fields[fm.group(1)] = fm.group(2).strip()
                j += 1

            upstream = fields.get("Upstream")
            added = fields.get("Added")
            remove_when = fields.get("Remove when")

            if not upstream:
                errors.append(
                    f"{rel}:{start_line}: WORKAROUND({wid}) missing '# Upstream: <url or none — reason>'"
                )
            elif not (
                upstream.startswith("https://")
                or upstream.startswith("http://")
                or upstream.lower().startswith("none")
            ):
                errors.append(
                    f"{rel}:{start_line}: WORKAROUND({wid}) Upstream must be a URL or start with 'none' (got: {upstream!r})"
                )

            if not added:
                errors.append(
                    f"{rel}:{start_line}: WORKAROUND({wid}) missing '# Added: YYYY-MM-DD'"
                )
            else:
                try:
                    datetime.date.fromisoformat(added)
                except ValueError:
                    errors.append(
                        f"{rel}:{start_line}: WORKAROUND({wid}) invalid Added date '{added}' (expected YYYY-MM-DD)"
                    )

            if not remove_when:
                errors.append(
                    f"{rel}:{start_line}: WORKAROUND({wid}) missing '# Remove when: <condition>'"
                )

            found.append(
                InlineWorkaround(
                    id=wid,
                    summary=summary,
                    file=rel,
                    line=start_line,
                    upstream=upstream,
                    added=added,
                    remove_when=remove_when,
                )
            )
            i = j

    return found, errors


def strip_md_cell(cell: str) -> str:
    val = cell.strip()
    if val.startswith("`") and val.endswith("`") and len(val) >= 2:
        val = val[1:-1].strip()
    m = MD_LINK_RE.match(val)
    if m:
        val = m.group(1).strip()
    return val


def parse_registry(repo: Path) -> tuple[list[RegistryEntry], list[str]]:
    reg_path = repo / "WORKAROUNDS.md"
    if not reg_path.is_file():
        return [], ["WORKAROUNDS.md not found in repository root"]

    lines = reg_path.read_text(encoding="utf-8").splitlines()
    entries: list[RegistryEntry] = []
    errors: list[str] = []

    in_section = False
    saw_header = False
    saw_sep = False

    for idx, raw in enumerate(lines, start=1):
        stripped = raw.strip()
        if stripped.startswith("## "):
            in_section = stripped.lower() == "## active workarounds"
            saw_header = False
            saw_sep = False
            continue
        if not in_section:
            continue
        if not stripped.startswith("|"):
            continue

        cells = [c.strip() for c in stripped.strip("|").split("|", 4)]
        if not saw_header:
            saw_header = True
            continue
        if not saw_sep:
            if all(set(c) <= {"-", ":", " "} and "-" in c for c in cells):
                saw_sep = True
                continue
            errors.append(
                f"WORKAROUNDS.md:{idx}: expected markdown table separator row after header"
            )
            saw_sep = True

        if len(cells) < 5:
            errors.append(
                f"WORKAROUNDS.md:{idx}: expected 5 table columns (ID | Location | Upstream | Added | Remove when)"
            )
            continue

        wid = strip_md_cell(cells[0])
        loc = strip_md_cell(cells[1]).split("#", 1)[0].lstrip("./")
        upstream = strip_md_cell(cells[2])
        added = strip_md_cell(cells[3])
        remove_when = cells[4].strip()

        if not wid:
            errors.append(f"WORKAROUNDS.md:{idx}: empty workaround ID")
            continue

        entries.append(
            RegistryEntry(
                id=wid,
                location=loc,
                upstream=upstream,
                added=added,
                remove_when=remove_when,
                line=idx,
            )
        )

    return entries, errors


def lint(repo: Path) -> tuple[list[InlineWorkaround], list[RegistryEntry], list[str]]:
    inline_items, errors = scan_inline_workarounds(repo)
    registry_items, reg_errors = parse_registry(repo)
    errors.extend(reg_errors)

    inline_by_id: dict[str, InlineWorkaround] = {}
    for item in inline_items:
        if item.id in inline_by_id:
            prev = inline_by_id[item.id]
            errors.append(
                f"{item.file}:{item.line}: duplicate workaround ID '{item.id}' (already defined at {prev.file}:{prev.line})"
            )
        else:
            inline_by_id[item.id] = item

    reg_by_id: dict[str, RegistryEntry] = {}
    for entry in registry_items:
        if entry.id in reg_by_id:
            errors.append(
                f"WORKAROUNDS.md:{entry.line}: duplicate registry ID '{entry.id}'"
            )
        else:
            reg_by_id[entry.id] = entry

    for wid, item in inline_by_id.items():
        if wid not in reg_by_id:
            errors.append(
                f"{item.file}:{item.line}: WORKAROUND({wid}) is missing from WORKAROUNDS.md"
            )
            continue
        reg = reg_by_id[wid]
        if not reg.location or reg.location != item.file:
            errors.append(
                f"WORKAROUNDS.md:{reg.line}: location for '{wid}' is '{reg.location}', expected '{item.file}'"
            )
        if item.upstream and reg.upstream != item.upstream:
            errors.append(
                f"WORKAROUNDS.md:{reg.line}: upstream for '{wid}' ('{reg.upstream}') does not match inline header ('{item.upstream}')"
            )

    for wid, reg in reg_by_id.items():
        if wid not in inline_by_id:
            errors.append(
                f"WORKAROUNDS.md:{reg.line}: registry entry '{wid}' has no matching '# WORKAROUND({wid}):' in any .nix file"
            )

    return inline_items, registry_items, errors


def fetch_github_issue(owner: str, repo_name: str, number: str) -> dict:
    endpoint = f"repos/{owner}/{repo_name}/issues/{number}"
    if shutil.which("gh"):
        proc = subprocess.run(
            ["gh", "api", endpoint],
            capture_output=True,
            text=True,
            timeout=20,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            return json.loads(proc.stdout)
        err_msg = proc.stderr.strip().splitlines()[0] if proc.stderr.strip() else f"exit {proc.returncode}"
        print(
            f"WARN: gh api {endpoint} failed ({err_msg}); falling back to urllib",
            file=sys.stderr,
        )

    url = f"https://api.github.com/{endpoint}"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "nixconf-check-workarounds",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def check_upstream(items: list[InlineWorkaround]) -> dict:
    checked = []
    resolved = []
    api_errors = []

    targets: list[tuple[InlineWorkaround, str, str, str, str]] = []
    unique_keys: dict[tuple[str, str, str], None] = {}
    for item in items:
        if not item.upstream:
            continue
        m = GITHUB_URL_RE.match(item.upstream)
        if not m:
            continue
        owner, repo_name, kind, number = m.groups()
        targets.append((item, owner, repo_name, kind, number))
        unique_keys[(owner, repo_name, number)] = None

    fetched: dict[tuple[str, str, str], dict] = {}
    fetch_errors: dict[tuple[str, str, str], str] = {}

    if unique_keys:
        max_workers = min(8, len(unique_keys))
        with ThreadPoolExecutor(max_workers=max_workers) as pool:
            future_map = {
                pool.submit(fetch_github_issue, owner, repo_name, number): (
                    owner,
                    repo_name,
                    number,
                )
                for owner, repo_name, number in unique_keys
            }
            for fut in as_completed(future_map):
                key = future_map[fut]
                try:
                    fetched[key] = fut.result()
                except Exception as exc:
                    fetch_errors[key] = str(exc)

    for item, owner, repo_name, kind, number in targets:
        key = (owner, repo_name, number)
        if key in fetch_errors:
            api_errors.append(
                {
                    "id": item.id,
                    "upstream": item.upstream,
                    "error": fetch_errors[key],
                }
            )
            continue

        data = fetched[key]
        state = data.get("state", "unknown")
        pr_info = data.get("pull_request") or {}
        merged_at = pr_info.get("merged_at")
        record = {
            "id": item.id,
            "file": item.file,
            "line": item.line,
            "summary": item.summary,
            "upstream": item.upstream,
            "kind": kind,
            "state": state,
            "merged": bool(merged_at),
            "merged_at": merged_at,
            "title": data.get("title", ""),
            "remove_when": item.remove_when,
        }
        checked.append(record)
        if state == "closed":
            resolved.append(record)

    return {
        "checked": checked,
        "resolved": resolved,
        "errors": api_errors,
    }


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Lint # WORKAROUND blocks against WORKAROUNDS.md and check upstream issue/PR status."
    )
    parser.add_argument("--repo", help="Path to nixconf repository root")
    parser.add_argument(
        "--lint",
        action="store_true",
        help="Validate inline # WORKAROUND(...) headers and WORKAROUNDS.md sync",
    )
    parser.add_argument(
        "--check-upstream",
        action="store_true",
        help="Query GitHub API to see if any tracked upstream issue/PR is closed/merged",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit machine-readable JSON output",
    )
    args = parser.parse_args()

    if not args.lint and not args.check_upstream:
        args.lint = True

    repo = find_repo_root(args.repo)
    inline_items, _reg_items, lint_errors = lint(repo)

    if lint_errors:
        if args.json:
            print(json.dumps({"lint_errors": lint_errors}, indent=2))
        else:
            for err in lint_errors:
                print(f"ERROR: {err}", file=sys.stderr)
        return 2 if args.check_upstream else 1

    if not args.check_upstream:
        if args.json:
            print(
                json.dumps(
                    {
                        "ok": True,
                        "count": len(inline_items),
                        "workarounds": [w.id for w in inline_items],
                    },
                    indent=2,
                )
            )
        else:
            print(
                f"Workarounds lint OK ({len(inline_items)} active workaround(s) verified)."
            )
        return 0

    result = check_upstream(inline_items)
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        print(
            f"Checked {len(result['checked'])} upstream GitHub link(s): "
            f"{len(result['resolved'])} closed/merged, {len(result['errors'])} error(s)."
        )
        for r in result["resolved"]:
            status = "merged" if r["merged"] else "closed"
            print(
                f"  RESOLVED [{status}] {r['id']} ({r['file']}:{r['line']}): {r['upstream']} — {r['title']}"
            )
        for e in result["errors"]:
            print(
                f"  WARN: failed to query {e['upstream']} ({e['id']}): {e['error']}",
                file=sys.stderr,
            )

    if result["resolved"]:
        return 10
    return 0


if __name__ == "__main__":
    sys.exit(main())
