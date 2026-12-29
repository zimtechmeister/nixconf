#!/usr/bin/env bash
set -euo pipefail

host="${HOST:?HOST is required}"
flake="${FLAKE:?FLAKE is required}"
cache="${CACHE:?CACHE is required}"

hc_url=""
if [ -r "${HC_URL_PATH}" ]; then
  hc_url="$(tr -d '\r\n' <"${HC_URL_PATH}")"
  hc_url="${hc_url%/}"
fi

hc_ping() {
  local suffix="${1:-}"
  local body="${2:-}"
  [ -n "$hc_url" ] || return 0
  local target="${hc_url}${suffix}"
  if [ -n "$body" ]; then
    printf '%s' "$body" | curl -fsS --connect-timeout 5 --max-time 15 --retry 3 \
      -K <(printf 'url = "%s"\n' "${target//\"/\\\"}") \
      --data-binary @- >/dev/null || true
  else
    curl -fsS --connect-timeout 5 --max-time 15 --retry 3 \
      -K <(printf 'url = "%s"\n' "${target//\"/\\\"}") >/dev/null || true
  fi
}

gc_root="/run/nixos-upgrade-result"

# shellcheck disable=SC2329
on_exit() {
  local rc=$?
  rm -f "$gc_root"
  if [ "$rc" -ne 0 ]; then
    local tail_logs
    tail_logs="$(journalctl -u nixos-upgrade.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
    hc_ping "/fail" "$tail_logs"
  fi
}
trap on_exit EXIT

hc_ping "/start"

outPath="$(nix eval --refresh --raw "${flake}#nixosConfigurations.${host}.config.system.build.toplevel.outPath")"
current="$(readlink -f /run/current-system)"
booted_sig="$(readlink -f /run/booted-system/initrd /run/booted-system/kernel /run/booted-system/kernel-modules)"
current_sig="$(readlink -f /run/current-system/initrd /run/current-system/kernel /run/current-system/kernel-modules)"

if [ "$outPath" = "$current" ]; then
  if [ "$booted_sig" = "$current_sig" ]; then
    echo "System is already up to date ($current)."
    hc_ping "" "Already up to date ($current)"
    exit 0
  fi

  echo "System $current is already installed but requires reboot (kernel/initrd/modules changed); ensuring boot entry..."
  nixos-rebuild boot --store-path "$outPath"
  summary="$(printf 'Already at %s\nRebooting in 1 minute (kernel/initrd/modules updated)\n' "$outPath")"
  hc_ping "" "$summary"
  echo "Scheduling reboot in 1 minute..."
  shutdown -r +1
  exit 0
fi

storeHash="${outPath#/nix/store/}"
storeHash="${storeHash%%-*}"

http_code="$(curl -sS -I -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 15 "${cache}/${storeHash}.narinfo" || echo "000")"
case "$http_code" in
  200)
    ;;
  404)
    echo "Target $outPath is not cached on ${cache} yet (HTTP 404); skipping upgrade."
    msg="Target $outPath was not cached on ${cache} yet; skipping upgrade."
    hc_ping "" "$msg"
    printf '%s\n' "$msg" | "${NOTIFY_BIN}" \
      --priority default \
      --tags warning \
      "[${host}] Upgrade skipped (not cached)" || true
    exit 0
    ;;
  *)
    echo "Error querying ${cache}/${storeHash}.narinfo: unexpected HTTP $http_code" >&2
    exit 1
    ;;
esac

echo "Found cached target $outPath on ${cache}; fetching from binary caches..."
nix-store --add-root "$gc_root" --indirect --realise "$outPath" --option max-jobs 0 --option fallback false

target_sig="$(readlink -f "$outPath/initrd" "$outPath/kernel" "$outPath/kernel-modules")"
needs_reboot=0
if [ "$booted_sig" != "$target_sig" ]; then
  needs_reboot=1
fi

if [ "$needs_reboot" = 1 ]; then
  echo "Kernel/initrd/modules changed; installing boot entry for $outPath..."
  nixos-rebuild boot --store-path "$outPath"
  reboot_note="Rebooting in 1 minute (kernel/initrd/modules updated)"
else
  echo "Activating $outPath..."
  nixos-rebuild switch --store-path "$outPath"
  reboot_note="Switched live (no reboot needed)"
fi

summary="$(printf 'From: %s\nTo:   %s\n%s\n' "$current" "$outPath" "$reboot_note")"
hc_ping "" "$summary"

if [ "$needs_reboot" = 1 ]; then
  echo "Scheduling reboot in 1 minute..."
  shutdown -r +1
fi
