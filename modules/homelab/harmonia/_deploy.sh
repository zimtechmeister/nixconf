#!/usr/bin/env bash
set -euo pipefail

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

# shellcheck disable=SC2329
on_exit() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    local tail_logs
    tail_logs="$(journalctl -u harmonia-deploy.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
    hc_ping "/fail" "$tail_logs"
  fi
}
trap on_exit EXIT

hc_ping "/start"

host="${HOST:?HOST is required}"
state_dir="/var/lib/harmonia-updater"
repo="${state_dir}/deploy-repo"
result_link="${state_dir}/result"
last_sha_file="${state_dir}/last-deployed-sha"
branch="master"
remote="git@github.com:zimtechmeister/nixconf.git"

export GIT_SSH_COMMAND="ssh -i ${DEPLOY_KEY} -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${GITHUB_KNOWN_HOSTS}"

if [ ! -d "$repo/.git" ]; then
  git clone --depth 1 --single-branch --branch "$branch" "$remote" "$repo"
else
  git -C "$repo" fetch --depth 1 origin "$branch"
  git -C "$repo" reset --hard
  git -C "$repo" clean -fd
  git -C "$repo" checkout -f -B "$branch" "origin/$branch"
fi

head_sha="$(git -C "$repo" rev-parse HEAD)"
current="$(readlink -f /run/current-system)"
booted_sig="$(readlink -f /run/booted-system/initrd /run/booted-system/kernel /run/booted-system/kernel-modules)"
current_sig="$(readlink -f /run/current-system/initrd /run/current-system/kernel /run/current-system/kernel-modules)"
last_sha="$(cat "$last_sha_file" 2>/dev/null || true)"

if [ "$head_sha" = "$last_sha" ] && [ "$booted_sig" = "$current_sig" ] && [ -L "$result_link" ] && [ "$(readlink -f "$result_link")" = "$current" ]; then
  echo "$host is already up to date at ${head_sha:0:8} ($current)."
  hc_ping "" "Already up to date (${head_sha:0:8})"
  exit 0
fi

echo "Building $host (and vps closure) at ${head_sha:0:8}..."
built="$(nix build --out-link "$result_link" --print-out-paths "${repo}#nixosConfigurations.${host}.config.system.build.toplevel")"
built_sig="$(readlink -f "$built/initrd" "$built/kernel" "$built/kernel-modules")"

if [ "$built" = "$current" ] && [ "$booted_sig" = "$current_sig" ]; then
  printf '%s\n' "$head_sha" >"$last_sha_file"
  echo "$host is already up to date ($current)."
  hc_ping "" "Already up to date ($current)"
  exit 0
fi

needs_reboot=0
if [ "$booted_sig" != "$built_sig" ]; then
  needs_reboot=1
fi

action="none"
if [ "$needs_reboot" = 1 ]; then
  echo "Kernel/initrd/modules changed; installing boot entry for $built..."
  nixos-rebuild boot --store-path "$built"
  action="boot (rebooting in 1m)"
elif [ "$built" != "$current" ]; then
  echo "Switching $host to $built..."
  nixos-rebuild switch --store-path "$built"
  action="switch"
fi

printf '%s\n' "$head_sha" >"$last_sha_file"
summary="$(printf 'Built: %s\nAction: %s\n' "$built" "$action")"
hc_ping "" "$summary"

if [ "$needs_reboot" = 1 ]; then
  echo "Scheduling reboot in 1 minute..."
  shutdown -r +1
fi
