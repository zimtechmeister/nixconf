#!/usr/bin/env bash
set -euo pipefail

host="${HOST:?HOST is required}"
state_dir="/var/lib/harmonia-updater"
repo="${state_dir}/nightly-repo"
last_failure="${state_dir}/last-failure"
gcroots_dir="${state_dir}/gcroots"
branch="master"
remote="git@github.com:zimtechmeister/nixconf.git"
github_nwo="zimtechmeister/nixconf"
project_dir="${PROJECT_DIR:?PROJECT_DIR is required}"
t3_user="${T3_USER:?T3_USER is required}"
t3_home="${T3_HOME:?T3_HOME is required}"
hosts_csv="${HOSTS_CSV:?HOSTS_CSV is required}"
t3_uid="$(id -u "$t3_user")"
today="$(date +%Y-%m-%d)"
handled_alert=0
run_logs=""

declare -a t3_provider_args=()
if [ -n "${T3_PROVIDER:-}" ] && [ -n "${T3_MODEL:-}" ]; then
  t3_provider_args=(--provider "$T3_PROVIDER" --model "$T3_MODEL")
fi

export GIT_SSH_COMMAND="ssh -i ${DEPLOY_KEY} -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${GITHUB_KNOWN_HOSTS}"

# shellcheck disable=SC2329
on_exit() {
  local rc=$?
  if [ -n "$run_logs" ] && [ -d "$run_logs" ]; then
    rm -rf "$run_logs"
  fi
  if [ "$rc" -ne 0 ] && [ "$handled_alert" = 0 ]; then
    local tail_logs
    tail_logs="$(journalctl -u nixconf-flake-update.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
    printf '%s' "$tail_logs" | "${NOTIFY_BIN}" \
      --priority high \
      --tags warning,rotating_light \
      "[$host] nixconf-flake-update failed unexpectedly" || true
  fi
}
trap on_exit EXIT

run_as_t3_user() {
  runuser -u "$t3_user" -- env \
    HOME="${t3_home}" \
    T3CODE_HOME="${t3_home}/.t3" \
    XDG_RUNTIME_DIR="/run/user/${t3_uid}" \
    SSH_AUTH_SOCK="/run/user/${t3_uid}/ssh-agent" \
    "$@"
}

find_open_pr_by_prefix() {
  local prefix="$1"
  run_as_t3_user gh pr list \
    --repo "$github_nwo" \
    --state open \
    --json number,headRefName,url 2>/dev/null \
    | jq -c --arg prefix "$prefix" 'map(select(.headRefName | startswith($prefix))) | .[0] // empty' \
    || true
}

choose_unique_branch() {
  local base_branch="$1"
  local candidate="$base_branch"
  if run_as_t3_user git -C "$project_dir" show-ref --verify --quiet "refs/heads/${candidate}" \
    || run_as_t3_user git -C "$project_dir" show-ref --verify --quiet "refs/remotes/origin/${candidate}"; then
    candidate="${base_branch}-$(date +%H%M%S)"
  fi
  printf '%s' "$candidate"
}

launch_t3_thread() {
  local title="$1"
  local branch_name="$2"
  local prompt_text="$3"
  local out=""
  local attempt

  run_as_t3_user git -C "$project_dir" fetch origin "$branch" >/dev/null 2>&1 || true

  for attempt in 1 2 3; do
    if out="$(printf '%s' "$prompt_text" | run_as_t3_user "${T3_BIN}" thread start \
      --title "$title" \
      --worktree "origin/${branch}" \
      --branch "$branch_name" \
      "${t3_provider_args[@]}" \
      --json \
      "$project_dir" -)"; then
      printf '%s' "$out"
      return 0
    fi
    echo "t3 thread start attempt ${attempt} failed; retrying in 5s..." >&2
    sleep 5
  done
  return 1
}

if [ ! -d "$repo/.git" ]; then
  git clone --branch "$branch" "$remote" "$repo"
else
  git -C "$repo" fetch origin "$branch"
  git -C "$repo" reset --hard
  git -C "$repo" clean -fd
  git -C "$repo" checkout -f -B "$branch" "origin/$branch"
fi

base_sha="$(git -C "$repo" rev-parse HEAD)"

(cd "$repo" && tack update)

lockChanged=0
if [ -n "$(git -C "$repo" status --porcelain .tack)" ]; then
  lockChanged=1
fi

if [ "$lockChanged" = 1 ] || [ "${FORCE_VERIFY:-0}" = 1 ]; then
  run_logs="${state_dir}/run-${today}-$$"
  mkdir -p "$run_logs"

  echo "Running local CI verification on updated tack pins (hosts: ${hosts_csv})..."
  set +e
  "${CI_VERIFY_BIN}" --repo "$repo" --hosts "${hosts_csv}" --log-dir "$run_logs" --gc-root-dir "$gcroots_dir"
  verify_rc=$?
  set -e

  if [ "$verify_rc" -eq 0 ]; then
    if [ "$lockChanged" = 1 ]; then
      git -C "$repo" fetch origin "$branch"
      remote_sha="$(git -C "$repo" rev-parse "origin/$branch")"
      if [ "$remote_sha" != "$base_sha" ]; then
        echo "origin/$branch advanced ($base_sha -> $remote_sha) during verification; skipping push."
      else
        echo "All checks passed; committing and pushing .tack..."
        git -C "$repo" add -A .tack
        git -C "$repo" \
          -c user.name="$host" \
          -c user.email="tim.zechmeister03@gmail.com" \
          commit -m "tack pins update"
        git -C "$repo" push origin "HEAD:${branch}"
        pushed_sha="$(git -C "$repo" rev-parse HEAD)"

        # Best-effort green commit status on master
        jq -n \
          --arg state "success" \
          --arg context "${host}/ci" \
          --arg description "Nightly tack pins verified (hosts=${hosts_csv}, packages, fmt, workarounds)" \
          '{state: $state, context: $context, description: $description}' \
          | run_as_t3_user gh api "repos/${github_nwo}/statuses/${pushed_sha}" \
            --method POST --input - >/dev/null 2>&1 || true

        echo "Pushed tack pins update ${pushed_sha:0:8} (verified hosts: ${hosts_csv})."
      fi
    else
      echo "FORCE_VERIFY passed with no tack pin changes."
    fi
    rm -rf "$run_logs"
    run_logs=""
  else
    echo "Nightly verification failed; staging failure artifacts for T3 autofix..."
    cp -r "$repo/.tack" "$run_logs/tack"
    printf '%s\n' "$base_sha" >"$run_logs/base_sha"
    chmod -R a+rX "$run_logs"
    rm -rf "$last_failure"
    mv "$run_logs" "$last_failure"
    run_logs=""

    failed_steps="$(jq -r '.failed | join(", ")' "$last_failure/summary.json" 2>/dev/null || echo "unknown")"

    existing_pr="$(find_open_pr_by_prefix "fix/flake-update-")"
    if [ -n "$existing_pr" ]; then
      pr_num="$(printf '%s' "$existing_pr" | jq -r '.number')"
      pr_url="$(printf '%s' "$existing_pr" | jq -r '.url')"
      echo "Open pins autofix PR #${pr_num} already exists (${pr_url}); skipping duplicate T3 thread."
      printf 'Failed steps: %s\nExisting open PR: %s\nLogs: %s/failure.log\n' \
        "$failed_steps" "$pr_url" "$last_failure" | "${NOTIFY_BIN}" \
        --priority default \
        --tags warning \
        "[$host] Nightly tack update still failing (PR #${pr_num} open)" || true
      handled_alert=1
      exit 1
    fi

    fix_branch="$(choose_unique_branch "fix/flake-update-${today}")"
    log_excerpt="$(tail -n 120 "$last_failure/failure.log" 2>/dev/null || true)"

    prompt="$(cat <<EOF
Nightly tack pins update verification failed on $host ($today).

- Base master commit: $base_sha
- Failed steps: $failed_steps
- Exact failing .tack directory: $last_failure/tack
- Full failure log: $last_failure/failure.log
- Structured summary: $last_failure/summary.json

## Instructions
1. Read AGENTS.md and WORKAROUNDS.md first.
2. Copy the exact failing .tack state into this worktree to reproduce:
   \`rm -rf ./.tack && cp -r $last_failure/tack ./.tack\`
3. Diagnose the failure(s) using the logs and local nix builds, and implement the cleanest fix.
4. Prefer fixes in this order:
   a. **Permanent fixes first** (adapting to renamed/removed module options, wrapper updates, etc.).
   b. **Upstream fix PR via \`tack\`**: if an open upstream PR already fixes the regression in a pin (e.g. a \`nixpkgs\` module/leaf package or a smaller pin like \`hyprland\`, \`noctalia\`, \`hjem\`, \`sops-nix\`, \`disko\`), prefer applying it with \`tack patch add <pin> <pr-url>\` (avoid patching \`nixpkgs\` if the PR triggers massive core rebuilds). \`tack update\` automatically removes PR patches once merged upstream, so no \`WORKAROUNDS.md\` entry is needed — just note the PR patch in the PR description.
   c. **Nix-side temporary workaround**: if no suitable upstream PR can be applied via \`tack\` and an \`overrideAttrs\`, \`override\`, custom patch, or version pin is required:
      - Document it directly above the code with a structured \`# WORKAROUND(<id>):\` header (\`Upstream:\`, \`Added:\`, \`Remove when:\`).
      - Search upstream (e.g. NixOS/nixpkgs issues/PRs) for the relevant issue or PR URL so future nightly runs can automatically detect when it resolves.
      - Add a Nix version guard (\`lib.warnIf\` / \`assert\`) when targeting a specific broken version.
      - Add the matching row to \`WORKAROUNDS.md\`.
5. Stage any new files with \`git add\`, run \`nix fmt -- .\` if needed, and run \`nix run .#ci-verify\` until every check (formatting, workarounds lint, all 4 active hosts, and custom packages) passes.
6. Commit all changes (including the updated \`.tack/\`), push branch \`$fix_branch\`, and run \`nix run .#ci-verify -- --publish-status\` so GitHub displays a green \`optiplex3000/ci\` check on the pushed HEAD commit.
7. Open a PR against \`master\` using \`gh pr create\` (and link it with \`link_pull_request\`). Include root cause, summary of fixes, local verification results, and a \`## Temporary Workarounds\` section if any workaround was added.
8. Do NOT merge the PR automatically — leave it green and ready for review.

## Failure Log Excerpt (tail)
\`\`\`
$log_excerpt
\`\`\`
EOF
)"

    if launched="$(launch_t3_thread "Fix nightly tack update (${today})" "$fix_branch" "$prompt")"; then
      thread_id="$(printf '%s' "$launched" | jq -r '.threadId // empty')"
      thread_link="$(printf '%s' "$launched" | jq -r '.link // empty')"
      echo "Launched T3 autofix thread ${thread_id} (${thread_link}) on branch ${fix_branch}."
      printf 'Failed steps: %s\nBranch: %s\nThread: %s\n' \
        "$failed_steps" "$fix_branch" "${thread_link:-$thread_id}" | "${NOTIFY_BIN}" \
        --priority high \
        --tags warning,wrench \
        "[$host] Tack update failed — T3 autofix started" || true
      handled_alert=1
      exit 1
    else
      echo "ERROR: Failed to launch T3 autofix thread after retries." >&2
      printf 'Failed steps: %s\nT3 autofix thread launch FAILED — manual check needed.\nLogs: %s/failure.log\n' \
        "$failed_steps" "$last_failure" | "${NOTIFY_BIN}" \
        --priority high \
        --tags warning,rotating_light \
        "[$host] Tack update failed (T3 launch failed)" || true
      handled_alert=1
      exit 1
    fi
  fi
else
  echo "No tack pin changes."
fi

if [ "${CHECK_WORKAROUNDS_UPSTREAM:-0}" = 1 ]; then
  # Check if any tracked # WORKAROUND upstream GitHub issues/PRs have closed/merged.
  set +e
  wa_json="$(run_as_t3_user "${CHECK_WORKAROUNDS_BIN}" --check-upstream --json --repo "$repo" 2>/dev/null)"
  wa_rc=$?
  set -e

  if [ "$wa_rc" -eq 10 ]; then
    existing_cleanup_pr="$(find_open_pr_by_prefix "cleanup/workarounds-")"
    if [ -n "$existing_cleanup_pr" ]; then
      cpr_num="$(printf '%s' "$existing_cleanup_pr" | jq -r '.number')"
      echo "Resolved workaround(s) detected, but cleanup PR #${cpr_num} is already open; skipping."
    else
      cleanup_branch="$(choose_unique_branch "cleanup/workarounds-${today}")"
      resolved_list="$(printf '%s' "$wa_json" | jq -r '.resolved[] | "- \(.id) (\(.file):\(.line)): \(.upstream) [\(.state)\(if .merged then ", merged" else "" end)] — remove when: \(.remove_when)"')"
      cleanup_prompt="$(cat <<EOF
Automated upstream check detected temporary workaround(s) in nixconf whose upstream GitHub issue/PR has closed ($today):

$resolved_list

## Instructions
1. Read AGENTS.md and WORKAROUNDS.md first.
2. For each resolved workaround above, check whether the upstream fix is now present in the current \`.tack/pins.lock.json\` (if the PR was just merged upstream and hasn't reached \`nixos-unstable\` yet, verify before removing; do NOT open a broken PR).
3. For each workaround that can now be cleanly removed:
   - Remove the temporary override/patch and its \`# WORKAROUND(<id>):\` comment header.
   - Remove its row from \`WORKAROUNDS.md\`.
4. Run \`nix fmt -- .\` if needed and run \`nix run .#ci-verify\` until every check passes.
5. If one or more workarounds were cleanly removed, commit, push branch \`$cleanup_branch\`, run \`nix run .#ci-verify -- --publish-status\`, and open a PR against \`master\` via \`gh pr create\` (and link it with \`link_pull_request\`). Do NOT merge automatically.
6. If none can be removed yet (e.g. upstream fix hasn't hit nixos-unstable), briefly report why and exit without opening a PR.
EOF
)"
      if cleanup_launched="$(launch_t3_thread "Clean up resolved workarounds (${today})" "$cleanup_branch" "$cleanup_prompt")"; then
        cthread_link="$(printf '%s' "$cleanup_launched" | jq -r '.link // .threadId // empty')"
        printf 'Resolved workarounds:\n%s\nThread: %s\n' "$resolved_list" "$cthread_link" | "${NOTIFY_BIN}" \
          --priority low \
          --tags broom \
          "[$host] Resolved workaround(s) — T3 cleanup started" || true
      fi
    fi
  fi
fi
