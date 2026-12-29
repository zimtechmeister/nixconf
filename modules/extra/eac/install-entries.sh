#!@bash@/bin/bash
# Installs the EAC boot path onto the ESP alongside Limine:
#
#   $ESP/EFI/nixos-eac/systemd-bootx64.efi     openSUSE-signed systemd-boot (byte-identical)
#   $ESP/EFI/nixos-eac/<hash>-bzImage.efi      openSUSE-signed kernel (byte-identical)
#   $ESP/EFI/nixos-eac/<hash>-initrd.efi       NixOS initrd of the EAC system ($system/eac)
#   $ESP/loader/loader.conf
#   $ESP/loader/entries/eac-generation-N.conf
#
# Usage: install-entries <esp> <system profile links...>
set -euo pipefail
export PATH=@path@

esp=${1:?usage: install-entries <esp> <system profile links...>}
shift
limit=@configurationLimit@
sdboot=@sdboot@/systemd-bootx64.efi
efiLabel=@efiLabel@
touchEfiVars=@canTouchEfiVariables@

dir="$esp/EFI/nixos-eac"
entries="$esp/loader/entries"
mkdir -p "$dir" "$entries"

log() { echo "eac: $*" >&2; }

# Copy atomically, only when content differs. Never re-sign anything.
install_file() {
  local src=$1 dst=$2
  if [ -e "$dst" ] && cmp -s "$src" "$dst"; then return 0; fi
  cp "$src" "$dst.tmp"
  sync -f "$dst.tmp" 2>/dev/null || true
  mv -f "$dst.tmp" "$dst"
}

install_file "$sdboot" "$dir/systemd-bootx64.efi"

declare -A keep=()

# Newest generations first.
mapfile -t links < <(for l in "$@"; do
  n=${l##*/system-}
  n=${n%-link}
  [[ $n =~ ^[0-9]+$ ]] && printf '%s %s\n' "$n" "$l"
done | sort -rn -k1,1)

installed=0
for line in "${links[@]}"; do
  [ "$installed" -lt "$limit" ] || break
  gen=${line%% *}
  link=${line#* }
  [ -e "$link/eac/kernel" ] || continue
  spec=$(readlink -f "$link/eac")

  kernel=$(readlink -f "$spec/kernel")
  initrd=$(readlink -f "$spec/initrd")
  # Store hashes make the file names content-addressed.
  kname="$(basename "$(dirname "$kernel")" | cut -c1-32)-bzImage.efi"
  iname="$(basename "$(dirname "$initrd")" | cut -c1-32)-initrd.efi"

  install_file "$kernel" "$dir/$kname"

  if [ -x "$spec/append-initrd-secrets" ]; then
    iname="${iname%.efi}-secrets-$gen.efi"
    tmp_initrd="$dir/$iname.tmp"
    (
      umask 077
      trap 'rm -f "$tmp_initrd"' EXIT
      cp --no-preserve=mode "$initrd" "$tmp_initrd"
      "$spec/append-initrd-secrets" "$tmp_initrd"
      sync -f "$tmp_initrd" 2>/dev/null || true
      mv -f "$tmp_initrd" "$dir/$iname"
    )
  else
    install_file "$initrd" "$dir/$iname"
  fi

  # `version` must be a plain version string; the date is the profile link's own mtime
  # (following it would give the store's 1970 timestamp).
  when=$(date -d "@$(stat -c %Y "$link")" +%F)
  entry="$entries/eac-generation-$gen.conf"
  cat >"$entry.tmp" <<EOF
title NixOS (EAC) - Generation $gen ($when)
version $gen
sort-key nixos-eac
linux /EFI/nixos-eac/$kname
initrd /EFI/nixos-eac/$iname
options init=$spec/init $(cat "$spec/kernel-params")
EOF
  mv -f "$entry.tmp" "$entry"

  keep["$dir/$kname"]=1
  keep["$dir/$iname"]=1
  keep["$entry"]=1
  installed=$((installed + 1))
  log "installed generation $gen"
done

if [ "$installed" = 0 ]; then
  log "no generation has an EAC system; nothing to install"
fi

# Configure systemd-boot to default to the EAC entry (Limine does not read loader.conf).
loader_conf="$esp/loader/loader.conf"
loader_tmp="$loader_conf.tmp"
cat >"$loader_tmp" <<EOF
default eac-generation-*.conf
timeout 3
editor no
EOF
if [ -e "$loader_conf" ] && cmp -s "$loader_tmp" "$loader_conf"; then
  rm -f "$loader_tmp"
else
  sync -f "$loader_tmp" 2>/dev/null || true
  mv -f "$loader_tmp" "$loader_conf"
fi

# Garbage-collect only our own files (including any stale .tmp files from failed runs).
shopt -s nullglob
for f in "$dir"/*-bzImage.efi "$dir"/*-initrd*.efi "$dir"/*.tmp "$entries"/eac-generation-*.conf "$entries"/*.tmp "$esp/loader"/*.tmp; do
  [ -n "${keep[$f]:-}" ] || {
    rm -f "$f"
    log "removed $(basename "$f")"
  }
done

# Firmware boot entry pointing straight at the openSUSE-signed systemd-boot.
# Preserves BootOrder so Limine remains first, keeping the EAC entry appended at the end.
if [ "$touchEfiVars" = 1 ]; then
  findEntry() {
    local out
    out=$(efibootmgr)
    awk -v label="$efiLabel" '
      /^Boot[0-9A-Fa-f]{4}\*? / {
        id = substr($1, 5, 4)
        rest = substr($0, length($1) + 2)
        sub(/\t.*/, "", rest)
        if (rest == label) { print id; exit }
      }
    ' <<< "$out"
  }
  num=$(findEntry)
  if [ -z "$num" ]; then
    src=$(findmnt -no SOURCE --target "$esp" 2>/dev/null || true)
    pkname=""
    part=""
    if [ -n "$src" ]; then
      read -r pkname part < <(lsblk -nd -o PKNAME,PARTN "$src" 2>/dev/null || true)
    fi
    if [ -z "$pkname" ] || [ -z "$part" ]; then
      log "cannot determine parent disk/partition for ESP ${src:-$esp}; skipping efibootmgr registration"
      exit 0
    fi
    disk="/dev/$pkname"
    order=$(efibootmgr | sed -n 's/^BootOrder: //p')
    efibootmgr -q -c -d "$disk" -p "$part" -L "$efiLabel" -l '\EFI\nixos-eac\systemd-bootx64.efi'
    num=$(findEntry)
    if [ -n "$order" ]; then
      if [ -n "$num" ] && [[ ",$order," != *",$num,"* ]]; then
        efibootmgr -q -o "${order},${num}"
      else
        efibootmgr -q -o "$order"
      fi
    fi
    log "created firmware boot entry Boot$num ($efiLabel)"
  fi
fi
