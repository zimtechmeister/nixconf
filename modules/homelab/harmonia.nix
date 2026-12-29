{self, ...}: {
  flake.nixosModules.harmonia = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.nixconf.flakeUpdater;
    system = pkgs.stdenv.hostPlatform.system;
    githubKnownHosts = pkgs.writeText "github-known-hosts" ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    '';
    git = "${pkgs.gitMinimal}/bin/git";
    ssh = "${pkgs.openssh}/bin/ssh";
    curl = "${pkgs.curl}/bin/curl";
    jq = "${pkgs.jq}/bin/jq";
    gh = "${pkgs.gh}/bin/gh";
    runuser = "${pkgs.util-linux}/bin/runuser";
    journalctl = "${pkgs.systemd}/bin/journalctl";
    shutdown = "${config.systemd.package}/bin/shutdown";
    nix = "${config.nix.package.out}/bin/nix";
    tack = "${pkgs.tack}/bin/tack";
    nixos-rebuild = "${config.system.build.nixos-rebuild}/bin/nixos-rebuild";
    readlink = "${pkgs.coreutils}/bin/readlink";
    tr = "${pkgs.coreutils}/bin/tr";
    date = "${pkgs.coreutils}/bin/date";
    id = "${pkgs.coreutils}/bin/id";
    tail = "${pkgs.coreutils}/bin/tail";
    chmod = "${pkgs.coreutils}/bin/chmod";
    cp = "${pkgs.coreutils}/bin/cp";
    mkdir = "${pkgs.coreutils}/bin/mkdir";
    rm = "${pkgs.coreutils}/bin/rm";
    mv = "${pkgs.coreutils}/bin/mv";
    sleep = "${pkgs.coreutils}/bin/sleep";
    deployKey = config.sops.secrets."github-deploy-key".path;
    hcUrlPath = config.sops.secrets."healthchecks-update-url".path;
    notifyBin = config.nixconf.monitoring.notifyBin;
    ciVerifyBin = lib.getExe self.packages.${system}.ci-verify;
    checkWorkaroundsBin = lib.getExe self.packages.${system}.check-workarounds;
    t3Bin = lib.getExe' self.packages.${system}.t3code "t3";
    hostsCsv = lib.concatStringsSep "," cfg.hosts;
    t3ProviderArg =
      lib.optionalString (cfg.t3Provider != null && cfg.t3Model != null)
      "--provider ${lib.escapeShellArg cfg.t3Provider} --model ${lib.escapeShellArg cfg.t3Model}";
  in {
    options.nixconf.flakeUpdater = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable nightly flake.lock update, local CI verification, and automatic T3 Code autofix threads on failure.";
      };

      schedule = lib.mkOption {
        type = lib.types.str;
        default = "*-*-* 02:30:00";
        description = "Systemd OnCalendar schedule for the nightly flake.lock update and verification run.";
      };

      hosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = ["optiplex3000" "vps" "t480" "tower"];
        description = "NixOS host configurations to build during nightly verification (and warm in Harmonia).";
      };

      projectDir = lib.mkOption {
        type = lib.types.str;
        default = "/home/tim/nixconf";
        description = "T3 Code project path on this host where autofix/cleanup worktree threads are launched.";
      };

      t3User = lib.mkOption {
        type = lib.types.str;
        default = config.nixconf.t3code.user;
        description = "User account running the T3 Code server and owning gh/git credentials.";
      };

      t3Provider = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "antigravity";
        description = "Optional T3 Code provider instance ID for automated threads (must be set together with t3Model).";
      };

      t3Model = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "gemini-4-neon";
        description = "Optional T3 Code model slug for automated threads (must be set together with t3Provider).";
      };

      checkWorkaroundsUpstream = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Check whether tracked # WORKAROUND upstream GitHub issues/PRs have closed and kick off a T3 cleanup thread.";
      };
    };

    config = {
      assertions = [
        {
          assertion = (cfg.t3Provider == null) == (cfg.t3Model == null);
          message = "nixconf.flakeUpdater.t3Provider and nixconf.flakeUpdater.t3Model must either both be set or both be null.";
        }
      ];

      sops.secrets."github-deploy-key" = {
        owner = "root";
        mode = "0400";
      };

      sops.secrets."healthchecks-update-url" = {
        owner = "root";
        mode = "0400";
      };

      # Serve optiplex3000's Nix store as a private binary cache (socket-activated, auto-signed),
      # exposed over Tailscale at https://harmonia.zechmeister.top without extra HTTP auth.
      services.harmonia.cache = {
        enable = true;
        signKeyPaths = [config.sops.secrets."nix-signing-key".path];
        settings = {
          bind = "127.0.0.1:5000";
          priority = 30;
        };
      };

      services.nginx.virtualHosts."harmonia.zechmeister.top" = {
        useACMEHost = "zechmeister.top";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:5000";
          extraConfig = ''
            proxy_buffering off;
          '';
        };
      };

      # Trust desktop binary caches so optiplex3000 can verify tower/t480 and desktop packages
      # without compiling Hyprland/Noctalia from source.
      nix.settings = lib.mkIf cfg.enable {
        extra-substituters = [
          "https://hyprland.cachix.org"
          "https://noctalia.cachix.org"
        ];
        extra-trusted-public-keys = [
          "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        ];
      };

      # Build and GC-root the vps closure on optiplex3000 so vps can pull everything
      # (including unfree packages like pangolin enterprise) straight from Harmonia.
      system.extraDependencies = [
        self.nixosConfigurations.vps.config.system.build.toplevel
      ];

      # Nightly flake updater & local CI:
      # Updates flake.lock, builds all active hosts + custom packages (warming Harmonia),
      # pushes flake.lock to master when green, or kicks off a T3 Code worktree thread
      # on optiplex3000 to fix failures and open a verified green PR.
      systemd.services.nixconf-flake-update = lib.mkIf cfg.enable {
        description = "Nightly nixconf flake.lock update, local CI verification, and T3 autofix";
        after = ["network-online.target"];
        wants = ["network-online.target"];
        restartIfChanged = false;
        unitConfig.X-StopOnRemoval = false;

        environment =
          config.nix.envVars
          // {
            HOME = "/root";
          };

        path = [
          pkgs.coreutils
          pkgs.gnutar
          pkgs.xz.bin
          pkgs.gzip
          pkgs.gitMinimal
          pkgs.openssh
          pkgs.jq
          pkgs.gh
          pkgs.tack
          config.nix.package.out
        ];

        serviceConfig = {
          Type = "oneshot";
          StateDirectory = "harmonia-updater";
          StateDirectoryMode = "0755";
          OOMScoreAdjust = 300;
        };

        script = ''
                    set -euo pipefail

                    host="${config.networking.hostName}"
                    state_dir="/var/lib/harmonia-updater"
                    repo="''${state_dir}/nightly-repo"
                    last_failure="''${state_dir}/last-failure"
                    branch="master"
                    remote="git@github.com:zimtechmeister/nixconf.git"
                    github_nwo="zimtechmeister/nixconf"
                    project_dir=${lib.escapeShellArg cfg.projectDir}
                    t3_user=${lib.escapeShellArg cfg.t3User}
                    t3_uid="$(${id} -u "$t3_user")"
                    today="$(${date} +%Y-%m-%d)"
                    handled_alert=0

                    export GIT_SSH_COMMAND="${ssh} -i ${deployKey} -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${githubKnownHosts}"

                    on_exit() {
                      local rc=$?
                      if [ "$rc" -ne 0 ] && [ "$handled_alert" = 0 ]; then
                        local tail_logs
                        tail_logs="$(${journalctl} -u nixconf-flake-update.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
                        printf '%s' "$tail_logs" | ${notifyBin} \
                          --priority high \
                          --tags warning,rotating_light \
                          "[$host] nixconf-flake-update failed unexpectedly" || true
                      fi
                    }
                    trap on_exit EXIT

                    run_as_t3_user() {
                      ${runuser} -u "$t3_user" -- env \
                        HOME="/home/''${t3_user}" \
                        T3CODE_HOME="/home/''${t3_user}/.t3" \
                        XDG_RUNTIME_DIR="/run/user/''${t3_uid}" \
                        SSH_AUTH_SOCK="/run/user/''${t3_uid}/ssh-agent" \
                        "$@"
                    }

                    find_open_pr_by_prefix() {
                      local prefix="$1"
                      run_as_t3_user ${gh} pr list \
                        --repo "$github_nwo" \
                        --state open \
                        --json number,headRefName,url \
                        --jq "map(select(.headRefName | startswith(\"$prefix\"))) | .[0] // empty" \
                        2>/dev/null || true
                    }

                    choose_unique_branch() {
                      local base_branch="$1"
                      local candidate="$base_branch"
                      if run_as_t3_user ${git} -C "$project_dir" show-ref --verify --quiet "refs/heads/''${candidate}" \
                        || run_as_t3_user ${git} -C "$project_dir" show-ref --verify --quiet "refs/remotes/origin/''${candidate}"; then
                        candidate="''${base_branch}-$(${date} +%H%M%S)"
                      fi
                      printf '%s' "$candidate"
                    }

                    launch_t3_thread() {
                      local title="$1"
                      local branch_name="$2"
                      local prompt_text="$3"
                      local out=""
                      local attempt

                      run_as_t3_user ${git} -C "$project_dir" fetch origin "$branch" >/dev/null 2>&1 || true

                      for attempt in 1 2 3; do
                        if out="$(printf '%s' "$prompt_text" | run_as_t3_user ${t3Bin} thread start \
                          --title "$title" \
                          --worktree "origin/''${branch}" \
                          --branch "$branch_name" \
                          ${t3ProviderArg} \
                          --json \
                          "$project_dir" -)"; then
                          printf '%s' "$out"
                          return 0
                        fi
                        echo "t3 thread start attempt ''${attempt} failed; retrying in 5s..." >&2
                        ${sleep} 5
                      done
                      return 1
                    }

                    if [ ! -d "$repo/.git" ]; then
                      ${git} clone --branch "$branch" "$remote" "$repo"
                    else
                      ${git} -C "$repo" fetch origin "$branch"
                      ${git} -C "$repo" reset --hard
                      ${git} -C "$repo" clean -fd
                      ${git} -C "$repo" checkout -f -B "$branch" "origin/$branch"
                    fi

                    base_sha="$(${git} -C "$repo" rev-parse HEAD)"

                    (cd "$repo" && ${tack} update)

                    lockChanged=0
                    if [ -n "$(${git} -C "$repo" status --porcelain .tack)" ]; then
                      lockChanged=1
                    fi

                    if [ "$lockChanged" = 1 ] || [ "''${FORCE_VERIFY:-0}" = 1 ]; then
                      run_logs="''${state_dir}/run-''${today}-$$"
                      ${mkdir} -p "$run_logs"

                      echo "Running local CI verification on updated tack pins (hosts: ${hostsCsv})..."
                      set +e
                      ${ciVerifyBin} --repo "$repo" --hosts "${hostsCsv}" --log-dir "$run_logs"
                      verify_rc=$?
                      set -e

                      if [ "$verify_rc" -eq 0 ]; then
                        if [ "$lockChanged" = 1 ]; then
                          ${git} -C "$repo" fetch origin "$branch"
                          remote_sha="$(${git} -C "$repo" rev-parse "origin/$branch")"
                          if [ "$remote_sha" != "$base_sha" ]; then
                            echo "origin/$branch advanced ($base_sha -> $remote_sha) during verification; skipping push."
                          else
                            echo "All checks passed; committing and pushing .tack..."
                            ${git} -C "$repo" add -A .tack
                            ${git} -C "$repo" \
                              -c user.name="$host" \
                              -c user.email="tim.zechmeister03@gmail.com" \
                              commit -m "tack pins update"
                            ${git} -C "$repo" push origin "HEAD:''${branch}"
                            pushed_sha="$(${git} -C "$repo" rev-parse HEAD)"

                            # Best-effort green commit status on master
                            ${jq} -n \
                              --arg state "success" \
                              --arg context "optiplex3000/ci" \
                              --arg description "Nightly tack pins verified (hosts=${hostsCsv}, packages, fmt, workarounds)" \
                              '{state: $state, context: $context, description: $description}' | \
                              run_as_t3_user ${gh} api "repos/''${github_nwo}/statuses/''${pushed_sha}" \
                                --method POST --input - >/dev/null 2>&1 || true

                            echo "Pushed tack pins update ''${pushed_sha:0:8} (verified hosts: ${hostsCsv})."
                          fi
                        else
                          echo "FORCE_VERIFY passed with no tack pin changes."
                        fi
                        ${rm} -rf "$run_logs"
                      else
                        echo "Nightly verification failed; staging failure artifacts for T3 autofix..."
                        ${cp} -r "$repo/.tack" "$run_logs/tack"
                        printf '%s\n' "$base_sha" >"$run_logs/base_sha"
                        ${chmod} -R a+rX "$run_logs"
                        ${rm} -rf "$last_failure"
                        ${mv} "$run_logs" "$last_failure"

                        failed_steps="$(${jq} -r '.failed | join(", ")' "$last_failure/summary.json" 2>/dev/null || echo "unknown")"

                        existing_pr="$(find_open_pr_by_prefix "fix/flake-update-")"
                        if [ -n "$existing_pr" ]; then
                          pr_num="$(printf '%s' "$existing_pr" | ${jq} -r '.number')"
                          pr_url="$(printf '%s' "$existing_pr" | ${jq} -r '.url')"
                          echo "Open pins autofix PR #''${pr_num} already exists (''${pr_url}); skipping duplicate T3 thread."
                          printf 'Failed steps: %s\nExisting open PR: %s\nLogs: %s/failure.log\n' \
                            "$failed_steps" "$pr_url" "$last_failure" | ${notifyBin} \
                            --priority default \
                            --tags warning \
                            "[$host] Nightly tack update still failing (PR #''${pr_num} open)" || true
                          handled_alert=1
                          exit 1
                        fi

                        fix_branch="$(choose_unique_branch "fix/flake-update-''${today}")"
                        log_excerpt="$(${tail} -n 120 "$last_failure/failure.log" 2>/dev/null || true)"

                        prompt="$(cat <<EOF
          Nightly tack pins update verification failed on optiplex3000 ($today).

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

                        if launched="$(launch_t3_thread "Fix nightly tack update (''${today})" "$fix_branch" "$prompt")"; then
                          thread_id="$(printf '%s' "$launched" | ${jq} -r '.threadId // empty')"
                          thread_link="$(printf '%s' "$launched" | ${jq} -r '.link // empty')"
                          echo "Launched T3 autofix thread ''${thread_id} (''${thread_link}) on branch ''${fix_branch}."
                          printf 'Failed steps: %s\nBranch: %s\nThread: %s\n' \
                            "$failed_steps" "$fix_branch" "''${thread_link:-$thread_id}" | ${notifyBin} \
                            --priority high \
                            --tags warning,wrench \
                            "[$host] Tack update failed — T3 autofix started" || true
                          handled_alert=1
                          exit 1
                        else
                          echo "ERROR: Failed to launch T3 autofix thread after retries." >&2
                          printf 'Failed steps: %s\nT3 autofix thread launch FAILED — manual check needed.\nLogs: %s/failure.log\n' \
                            "$failed_steps" "$last_failure" | ${notifyBin} \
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

                    ${lib.optionalString cfg.checkWorkaroundsUpstream ''
                        # Check if any tracked # WORKAROUND upstream GitHub issues/PRs have closed/merged.
                        set +e
                        wa_json="$(run_as_t3_user ${checkWorkaroundsBin} --check-upstream --json --repo "$repo" 2>/dev/null)"
                        wa_rc=$?
                        set -e

                        if [ "$wa_rc" -eq 10 ]; then
                          existing_cleanup_pr="$(find_open_pr_by_prefix "cleanup/workarounds-")"
                          if [ -n "$existing_cleanup_pr" ]; then
                            cpr_num="$(printf '%s' "$existing_cleanup_pr" | ${jq} -r '.number')"
                            echo "Resolved workaround(s) detected, but cleanup PR #''${cpr_num} is already open; skipping."
                          else
                            cleanup_branch="$(choose_unique_branch "cleanup/workarounds-''${today}")"
                            resolved_list="$(printf '%s' "$wa_json" | ${jq} -r '.resolved[] | "- \(.id) (\(.file):\(.line)): \(.upstream) [\(.state)\(if .merged then ", merged" else "" end)] — remove when: \(.remove_when)"')"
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
                            if cleanup_launched="$(launch_t3_thread "Clean up resolved workarounds (''${today})" "$cleanup_branch" "$cleanup_prompt")"; then
                              cthread_link="$(printf '%s' "$cleanup_launched" | ${jq} -r '.link // .threadId // empty')"
                              printf 'Resolved workarounds:\n%s\nThread: %s\n' "$resolved_list" "$cthread_link" | ${notifyBin} \
                                --priority low \
                                --tags broom \
                                "[$host] Resolved workaround(s) — T3 cleanup started" || true
                            fi
                          fi
                        fi
          ''}
        '';
      };

      systemd.timers.nixconf-flake-update = lib.mkIf cfg.enable {
        description = "Nightly nixconf flake.lock update and verification";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = cfg.schedule;
          RandomizedDelaySec = "15min";
          Persistent = true;
        };
      };

      # Nightly host deployment: pulls the already-verified master branch (no separate flake update),
      # builds optiplex3000 (+ vps closure via extraDependencies, warming Harmonia), activates,
      # and reboots if kernel/initrd/modules changed.
      systemd.services.harmonia-deploy = {
        description = "Pull nixconf master, build & activate optiplex3000 (+ vps cache)";
        after = ["network-online.target"];
        wants = ["network-online.target"];
        restartIfChanged = false;
        unitConfig.X-StopOnRemoval = false;

        environment =
          config.nix.envVars
          // {
            HOME = "/root";
          };

        path = with pkgs; [
          coreutils
          gnutar
          xz.bin
          gzip
          gitMinimal
          openssh
          config.nix.package.out
        ];

        serviceConfig = {
          Type = "oneshot";
          StateDirectory = "harmonia-updater";
          StateDirectoryMode = "0755";
        };

        script = ''
          set -euo pipefail

          hc_url=""
          if [ -r "${hcUrlPath}" ]; then
            hc_url="$(${tr} -d '\r\n' < "${hcUrlPath}")"
            hc_url="''${hc_url%/}"
          fi

          hc_ping() {
            local suffix="''${1:-}"
            local body="''${2:-}"
            [ -n "$hc_url" ] || return 0
            local target="''${hc_url}''${suffix}"
            if [ -n "$body" ]; then
              printf '%s' "$body" | ${curl} -fsS --connect-timeout 5 --max-time 15 --retry 3 \
                -K <(printf 'url = "%s"\n' "''${target//\"/\\\"}") \
                --data-binary @- >/dev/null || true
            else
              ${curl} -fsS --connect-timeout 5 --max-time 15 --retry 3 \
                -K <(printf 'url = "%s"\n' "''${target//\"/\\\"}") >/dev/null || true
            fi
          }

          on_exit() {
            local rc=$?
            if [ "$rc" -ne 0 ]; then
              local tail_logs
              tail_logs="$(${journalctl} -u harmonia-deploy.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
              hc_ping "/fail" "$tail_logs"
            fi
          }
          trap on_exit EXIT

          hc_ping "/start"

          host="${config.networking.hostName}"
          repo="/var/lib/harmonia-updater/deploy-repo"
          result_link="/var/lib/harmonia-updater/result"
          branch="master"
          remote="git@github.com:zimtechmeister/nixconf.git"

          export GIT_SSH_COMMAND="${ssh} -i ${deployKey} -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${githubKnownHosts}"

          if [ ! -d "$repo/.git" ]; then
            ${git} clone --branch "$branch" "$remote" "$repo"
          else
            ${git} -C "$repo" fetch origin "$branch"
            ${git} -C "$repo" reset --hard
            ${git} -C "$repo" clean -fd
            ${git} -C "$repo" checkout -f -B "$branch" "origin/$branch"
          fi

          outPath="$(${nix} eval --raw "''${repo}#nixosConfigurations.''${host}.config.system.build.toplevel.outPath")"
          current="$(${readlink} -f /run/current-system)"
          booted_sig="$(${readlink} -f /run/booted-system/initrd /run/booted-system/kernel /run/booted-system/kernel-modules)"
          current_sig="$(${readlink} -f /run/current-system/initrd /run/current-system/kernel /run/current-system/kernel-modules)"

          if [ "$outPath" = "$current" ] && [ "$booted_sig" = "$current_sig" ]; then
            echo "$host is already up to date ($current)."
            hc_ping "" "Already up to date ($current)"
            exit 0
          fi

          echo "Building $host (and vps closure)..."
          built="$(${nix} build --out-link "$result_link" --print-out-paths "''${repo}#nixosConfigurations.''${host}.config.system.build.toplevel")"
          built_sig="$(${readlink} -f "$built/initrd" "$built/kernel" "$built/kernel-modules")"

          needs_reboot=0
          if [ "$booted_sig" != "$built_sig" ]; then
            needs_reboot=1
          fi

          action="none"
          if [ "$needs_reboot" = 1 ]; then
            echo "Kernel/initrd/modules changed; installing boot entry for $built..."
            ${nixos-rebuild} boot --store-path "$built"
            action="boot (rebooting in 1m)"
          elif [ "$built" != "$current" ]; then
            echo "Switching $host to $built..."
            ${nixos-rebuild} switch --store-path "$built"
            action="switch"
          fi

          summary="$(printf 'Built: %s\nAction: %s\n' "$built" "$action")"
          hc_ping "" "$summary"

          if [ "$needs_reboot" = 1 ]; then
            echo "Scheduling reboot in 1 minute..."
            ${shutdown} -r +1
          fi
        '';
      };

      systemd.timers.harmonia-deploy = {
        description = "Nightly nixconf deployment and Harmonia cache build";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = "*-*-* 03:15:00";
          RandomizedDelaySec = "15min";
          Persistent = true;
        };
      };
    };
  };
}
