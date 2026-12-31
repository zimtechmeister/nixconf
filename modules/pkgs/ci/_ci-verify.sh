#!/usr/bin/env bash
set -euo pipefail

repo=""
hosts_csv="optiplex3000,vps,t480,tower"
sequential_hosts=0
check_packages=1
check_fmt=1
check_workarounds=1
publish_status=0
status_context="optiplex3000/ci"
target_url=""
log_dir=""
gc_root_dir=""

usage() {
  cat <<'EOF'
Usage: ci-verify [options]

Options:
  --repo <path>             Repository root (default: git rev-parse --show-toplevel)
  --hosts <csv>             Comma-separated NixOS hosts to build (default: optiplex3000,vps,t480,tower)
  --sequential-hosts        Build NixOS hosts one at a time instead of in a single batched eval
  --no-packages             Skip building flake packages.<system>.*
  --skip-fmt                Skip alejandra formatting check
  --skip-workarounds        Skip check-workarounds --lint
  --publish-status          Publish GitHub commit status on HEAD (requires clean tree & gh auth)
  --status-context <name>   GitHub commit status context (default: optiplex3000/ci)
  --target-url <url>        Optional target_url attached to GitHub commit status
  --log-dir <dir>           Directory to write per-step logs, failure.log, and summary.json
  --gc-root-dir <dir>       Pin built host and package closures as GC roots in <dir> on pass
  -h, --help                Show this help
EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    echo "ERROR: $1 requires a value" >&2
    usage >&2
    exit 2
  fi
}

join_by() {
  local sep="$1"
  shift
  local first=1 item
  for item in "$@"; do
    if [ "$first" = 1 ]; then
      printf '%s' "$item"
      first=0
    else
      printf '%s%s' "$sep" "$item"
    fi
  done
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo)
      require_arg "$@"
      repo="$2"
      shift 2
      ;;
    --hosts)
      require_arg "$@"
      hosts_csv="$2"
      shift 2
      ;;
    --sequential-hosts)
      sequential_hosts=1
      shift
      ;;
    --no-packages)
      check_packages=0
      shift
      ;;
    --skip-fmt)
      check_fmt=0
      shift
      ;;
    --skip-workarounds)
      check_workarounds=0
      shift
      ;;
    --publish-status)
      publish_status=1
      shift
      ;;
    --status-context)
      require_arg "$@"
      status_context="$2"
      shift 2
      ;;
    --target-url)
      require_arg "$@"
      target_url="$2"
      shift 2
      ;;
    --log-dir)
      require_arg "$@"
      log_dir="$2"
      shift 2
      ;;
    --gc-root-dir)
      require_arg "$@"
      gc_root_dir="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$repo" ]; then
  repo="$(git rev-parse --show-toplevel)"
fi
repo="$(cd "$repo" && pwd -P)"

cleanup_tmp=0
if [ -z "$log_dir" ]; then
  log_dir="$(mktemp -d)"
  cleanup_tmp=1
else
  mkdir -p "$log_dir"
fi

gc_staging_dir=""
if [ -n "$gc_root_dir" ]; then
  mkdir -p "$gc_root_dir"
  gc_staging_dir="$(mktemp -d "${gc_root_dir}/.staging.XXXXXX")"
fi

github_nwo=""
head_sha=""
status_published=0
status_finalized=0

# shellcheck disable=SC2329
cleanup() {
  if [ "$status_published" = 1 ] && [ "$status_finalized" = 0 ]; then
    post_github_status "error" "CI verification aborted unexpectedly before completion" || true
  fi
  if [ -n "$gc_staging_dir" ] && [ -d "$gc_staging_dir" ]; then
    rm -rf "$gc_staging_dir"
  fi
  if [ "$cleanup_tmp" = 1 ]; then
    rm -rf "$log_dir"
  fi
}
trap cleanup EXIT

resolve_github_repo() {
  local remote_url
  remote_url="$(git -C "$repo" remote get-url origin)"
  case "$remote_url" in
    git@github.com:*)
      github_nwo="${remote_url#git@github.com:}"
      ;;
    https://github.com/*)
      github_nwo="${remote_url#https://github.com/}"
      ;;
    ssh://git@github.com/*)
      github_nwo="${remote_url#ssh://git@github.com/}"
      ;;
    *)
      echo "ERROR: Cannot derive GitHub owner/repo from origin URL: $remote_url" >&2
      exit 1
      ;;
  esac
  github_nwo="${github_nwo%.git}"
}

post_github_status() {
  local state="$1"
  local description="$2"
  # GitHub commit status description max length is 140 chars
  if [ "${#description}" -gt 140 ]; then
    description="${description:0:137}..."
  fi
  local payload
  if [ -n "$target_url" ]; then
    payload="$(jq -n \
      --arg state "$state" \
      --arg context "$status_context" \
      --arg description "$description" \
      --arg target_url "$target_url" \
      '{state: $state, context: $context, description: $description, target_url: $target_url}')"
  else
    payload="$(jq -n \
      --arg state "$state" \
      --arg context "$status_context" \
      --arg description "$description" \
      '{state: $state, context: $context, description: $description}')"
  fi

  printf '%s' "$payload" | gh api "repos/${github_nwo}/statuses/${head_sha}" \
    --method POST \
    --input - >/dev/null
}

promote_gc_roots() {
  local prefix="$1"
  [ -n "$gc_root_dir" ] || return 0
  rm -f "${gc_root_dir}/${prefix}" "${gc_root_dir}/${prefix}-"*
  local link target dest
  for link in "${gc_staging_dir}/${prefix}" "${gc_staging_dir}/${prefix}-"*; do
    [ -L "$link" ] || continue
    target="$(readlink -f "$link")"
    dest="${gc_root_dir}/$(basename "$link")"
    # Register an indirect GC root at the final path; moving a staging symlink leaves
    # Nix's /nix/var/nix/gcroots/auto entry pointing at the deleted staging directory.
    nix-store --add-root "$dest" --indirect --realise "$target" >/dev/null
    rm -f "$link"
  done
}

if [ "$publish_status" = 1 ]; then
  if [ -n "$(git -C "$repo" status --porcelain)" ]; then
    echo "ERROR: --publish-status requires a clean working tree so the tested code matches pushed HEAD." >&2
    exit 1
  fi
  resolve_github_repo
  head_sha="$(git -C "$repo" rev-parse HEAD)"
  echo "Publishing pending status '${status_context}' on ${github_nwo}@${head_sha:0:8}..."
  post_github_status "pending" "Running optiplex3000 CI verification..."
  status_published=1
fi

declare -a passed_steps=()
declare -a failed_steps=()
results_jsonl="${log_dir}/results.jsonl"
failure_log="${log_dir}/failure.log"
: >"$results_jsonl"
: >"$failure_log"

record_step() {
  local name="$1"
  local status="$2"
  local duration="$3"
  local logfile="$4"

  jq -n \
    --arg name "$name" \
    --arg status "$status" \
    --argjson duration_sec "$duration" \
    --arg log "$logfile" \
    '{name: $name, status: $status, duration_sec: $duration_sec, log: $log}' >>"$results_jsonl"
}

run_step() {
  local name="$1"
  shift
  local safe_name="${name//[^a-zA-Z0-9._-]/_}"
  local logfile="${log_dir}/${safe_name}.log"
  local start_ts end_ts duration rc

  echo "==> [${name}]"
  start_ts="$(date +%s)"
  set +e
  "$@" >"$logfile" 2>&1
  rc=$?
  set -e
  end_ts="$(date +%s)"
  duration=$((end_ts - start_ts))

  if [ "$rc" -eq 0 ]; then
    echo "    PASS (${duration}s)"
    passed_steps+=("$name")
    record_step "$name" "pass" "$duration" "$logfile"
  else
    echo "    FAIL (${duration}s, exit $rc)"
    tail -n 40 "$logfile" | sed 's/^/    | /'
    failed_steps+=("$name")
    record_step "$name" "fail" "$duration" "$logfile"
    {
      echo "================================================================"
      echo "FAILED STEP: ${name} (exit ${rc}, ${duration}s)"
      echo "================================================================"
      cat "$logfile"
      echo ""
    } >>"$failure_log"
  fi
}

# 1. Formatting check
if [ "$check_fmt" = 1 ]; then
  run_step "fmt" alejandra --exclude "${repo}/.tack" --check "$repo"
fi

# 2. Workarounds lint check
if [ "$check_workarounds" = 1 ]; then
  run_step "workarounds" check-workarounds --lint --repo "$repo"
fi

# 3. NixOS host builds (batched in one eval/build by default, with per-host fallback on failure)
IFS=',' read -r -a raw_hosts <<<"$hosts_csv"
declare -a hosts=()
declare -a host_installables=()
for host in "${raw_hosts[@]}"; do
  [ -n "$host" ] || continue
  hosts+=("$host")
  host_installables+=("${repo}#nixosConfigurations.${host}.config.system.build.toplevel")
done

if [ "${#hosts[@]}" -gt 0 ]; then
  if [ "$sequential_hosts" = 1 ] || [ "${#hosts[@]}" -eq 1 ]; then
    for host in "${hosts[@]}"; do
      if [ -n "$gc_staging_dir" ]; then
        run_step "host:${host}" nix build --out-link "${gc_staging_dir}/host-${host}" "${repo}#nixosConfigurations.${host}.config.system.build.toplevel"
      else
        run_step "host:${host}" nix build --no-link "${repo}#nixosConfigurations.${host}.config.system.build.toplevel"
      fi
    done
    if [ "${#failed_steps[@]}" -eq 0 ] && [ -n "$gc_staging_dir" ]; then
      for host in "${hosts[@]}"; do
        promote_gc_roots "host-${host}"
      done
    fi
  else
    host_batch_log="${log_dir}/hosts_batch.log"
    echo "==> [hosts (${#hosts[@]} hosts: $(join_by ', ' "${hosts[@]}"))]"
    start_ts="$(date +%s)"
    set +e
    if [ -n "$gc_staging_dir" ]; then
      nix build --out-link "${gc_staging_dir}/hosts" "${host_installables[@]}" >"$host_batch_log" 2>&1
    else
      nix build --no-link "${host_installables[@]}" >"$host_batch_log" 2>&1
    fi
    host_batch_rc=$?
    set -e
    end_ts="$(date +%s)"
    host_batch_dur=$((end_ts - start_ts))

    if [ "$host_batch_rc" -eq 0 ]; then
      echo "    PASS (${host_batch_dur}s)"
      for host in "${hosts[@]}"; do
        passed_steps+=("host:${host}")
      done
      record_step "hosts" "pass" "$host_batch_dur" "$host_batch_log"
      promote_gc_roots "hosts"
    else
      echo "    Batch host build failed (${host_batch_dur}s); narrowing down per host..."
      for host in "${hosts[@]}"; do
        run_step "host:${host}" nix build --no-link "${repo}#nixosConfigurations.${host}.config.system.build.toplevel"
      done
    fi
  fi
fi

# 4. Custom flake packages
if [ "$check_packages" = 1 ]; then
  eval_log="${log_dir}/packages_eval.log"
  system="${CI_VERIFY_SYSTEM:-$(nix eval --impure --raw --expr 'builtins.currentSystem')}"
  set +e
  pkg_json="$(nix eval --json "${repo}#packages.${system}" --apply 'builtins.attrNames' 2>"$eval_log")"
  eval_rc=$?
  set -e

  if [ "$eval_rc" -ne 0 ]; then
    echo "==> [packages:eval]"
    echo "    FAIL (exit ${eval_rc})"
    tail -n 40 "$eval_log" | sed 's/^/    | /'
    failed_steps+=("packages:eval")
    record_step "packages:eval" "fail" "0" "$eval_log"
    {
      echo "================================================================"
      echo "FAILED STEP: packages:eval (exit ${eval_rc})"
      echo "================================================================"
      cat "$eval_log"
      echo ""
    } >>"$failure_log"
  else
    mapfile -t pkg_names < <(printf '%s' "$pkg_json" | jq -r '.[]')

    if [ "${#pkg_names[@]}" -gt 0 ]; then
      declare -a pkg_installables=()
      for pkg in "${pkg_names[@]}"; do
        pkg_installables+=("${repo}#packages.${system}.${pkg}")
      done

      batch_log="${log_dir}/packages_batch.log"
      echo "==> [packages (${#pkg_names[@]} packages)]"
      start_ts="$(date +%s)"
      set +e
      if [ -n "$gc_staging_dir" ]; then
        nix build --out-link "${gc_staging_dir}/packages" "${pkg_installables[@]}" >"$batch_log" 2>&1
      else
        nix build --no-link "${pkg_installables[@]}" >"$batch_log" 2>&1
      fi
      batch_rc=$?
      set -e
      end_ts="$(date +%s)"
      batch_dur=$((end_ts - start_ts))

      if [ "$batch_rc" -eq 0 ]; then
        echo "    PASS (${batch_dur}s)"
        passed_steps+=("packages")
        record_step "packages" "pass" "$batch_dur" "$batch_log"
        promote_gc_roots "packages"
      else
        echo "    Batch build failed (${batch_dur}s); narrowing down per package..."
        for pkg in "${pkg_names[@]}"; do
          run_step "pkg:${pkg}" nix build --no-link "${repo}#packages.${system}.${pkg}"
        done
      fi
    fi
  fi
fi

# Build summary.json
jq -s \
  --arg repo "$repo" \
  --argjson passed "$(printf '%s\n' "${passed_steps[@]:-}" | jq -R . | jq -s 'map(select(length > 0))')" \
  --argjson failed "$(printf '%s\n' "${failed_steps[@]:-}" | jq -R . | jq -s 'map(select(length > 0))')" \
  '{
    ok: ($failed | length == 0),
    repo: $repo,
    passed: $passed,
    failed: $failed,
    steps: .
  }' "$results_jsonl" >"${log_dir}/summary.json"

echo ""
if [ "${#failed_steps[@]}" -eq 0 ]; then
  passed_csv="$(join_by ', ' "${passed_steps[@]}")"
  summary_msg="Passed (${#passed_steps[@]} checks: ${passed_csv})"
  echo "CI VERIFY PASSED: ${summary_msg}"
  if [ "$publish_status" = 1 ]; then
    post_github_status "success" "$summary_msg"
    status_finalized=1
    echo "Published green '${status_context}' status on ${github_nwo}@${head_sha:0:8}."
  fi
  exit 0
else
  failed_csv="$(join_by ', ' "${failed_steps[@]}")"
  summary_msg="Failed: ${failed_csv}"
  echo "CI VERIFY FAILED: ${summary_msg}" >&2
  if [ "$publish_status" = 1 ]; then
    post_github_status "failure" "$summary_msg"
    status_finalized=1
    echo "Published red '${status_context}' status on ${github_nwo}@${head_sha:0:8}." >&2
  fi
  exit 1
fi
