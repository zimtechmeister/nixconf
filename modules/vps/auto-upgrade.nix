{
  flake.nixosModules.vps-auto-upgrade = {
    config,
    lib,
    pkgs,
    ...
  }: let
    flake = "github:zimtechmeister/nixconf";
    cache = "https://harmonia.zechmeister.top";
    nix = "${config.nix.package.out}/bin/nix";
    nix-store = "${config.nix.package.out}/bin/nix-store";
    nixos-rebuild = "${config.system.build.nixos-rebuild}/bin/nixos-rebuild";
    curl = "${pkgs.curl}/bin/curl";
    journalctl = "${pkgs.systemd}/bin/journalctl";
    shutdown = "${config.systemd.package}/bin/shutdown";
    readlink = "${pkgs.coreutils}/bin/readlink";
    tr = "${pkgs.coreutils}/bin/tr";
    hcUrlPath = config.sops.secrets."healthchecks-update-url".path;
    notifyBin = config.nixconf.monitoring.notifyBin;
  in {
    sops.secrets."healthchecks-update-url" = {
      owner = "root";
      mode = "0400";
    };

    system.autoUpgrade = {
      enable = true;
      inherit flake;
      dates = "Mon *-*-* 04:00:00";
      randomizedDelaySec = "30min";
      persistent = true;
      allowReboot = true;
    };

    # Only upgrade if optiplex3000's private Harmonia cache (over Tailscale) has
    # already built the exact target closure, and forbid local builds so the 2 GiB
    # VPS never OOMs.
    # Note: systemd.services.nixos-upgrade.script is replaced via mkForce, so
    # system.autoUpgrade is used strictly for its timer/unit scaffolding.
    systemd.services.nixos-upgrade = {
      after = ["tailscaled.service"];
      wants = ["tailscaled.service"];
      script = lib.mkForce ''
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

        gc_root="/run/nixos-upgrade-result"

        on_exit() {
          local rc=$?
          ${pkgs.coreutils}/bin/rm -f "$gc_root"
          if [ "$rc" -ne 0 ]; then
            local tail_logs
            tail_logs="$(${journalctl} -u nixos-upgrade.service -n 30 --no-pager --output=short-iso 2>&1 || true)"
            hc_ping "/fail" "$tail_logs"
          fi
        }
        trap on_exit EXIT

        hc_ping "/start"

        outPath="$(${nix} eval --refresh --raw "${flake}#nixosConfigurations.${config.networking.hostName}.config.system.build.toplevel.outPath")"
        current="$(${readlink} -f /run/current-system)"
        booted_sig="$(${readlink} -f /run/booted-system/initrd /run/booted-system/kernel /run/booted-system/kernel-modules)"
        current_sig="$(${readlink} -f /run/current-system/initrd /run/current-system/kernel /run/current-system/kernel-modules)"

        if [ "$outPath" = "$current" ]; then
          if [ "$booted_sig" = "$current_sig" ]; then
            echo "System is already up to date ($current)."
            hc_ping "" "Already up to date ($current)"
            exit 0
          fi

          echo "System $current is already installed but requires reboot (kernel/initrd/modules changed); ensuring boot entry..."
          ${nixos-rebuild} boot --store-path "$outPath"
          summary="$(printf 'Already at %s\nRebooting in 1 minute (kernel/initrd/modules updated)\n' "$outPath")"
          hc_ping "" "$summary"
          printf '%s' "$summary" | ${notifyBin} \
            --priority low \
            --tags arrows_counterclockwise \
            "[${config.networking.hostName}] Rebooting for pending kernel update" || true
          echo "Scheduling reboot in 1 minute..."
          ${shutdown} -r +1
          exit 0
        fi

        storeHash="''${outPath#/nix/store/}"
        storeHash="''${storeHash%%-*}"

        http_code="$(${curl} -sS -I -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 15 "${cache}/''${storeHash}.narinfo")"
        case "$http_code" in
          200)
            ;;
          404)
            echo "Target $outPath is not cached on ${cache} yet (HTTP 404); skipping upgrade."
            msg="Target $outPath was not cached on ${cache} yet; skipping upgrade."
            hc_ping "" "$msg"
            printf '%s\n' "$msg" | ${notifyBin} \
              --priority default \
              --tags warning \
              "[${config.networking.hostName}] Upgrade skipped (not cached)" || true
            exit 0
            ;;
          *)
            echo "Error querying ${cache}/''${storeHash}.narinfo: unexpected HTTP $http_code" >&2
            exit 1
            ;;
        esac

        echo "Found cached target $outPath on ${cache}; fetching from binary caches..."
        ${nix-store} --add-root "$gc_root" --indirect --realise "$outPath" --option max-jobs 0 --option fallback false

        target_sig="$(${readlink} -f "$outPath/initrd" "$outPath/kernel" "$outPath/kernel-modules")"
        needs_reboot=0
        if [ "$booted_sig" != "$target_sig" ]; then
          needs_reboot=1
        fi

        if [ "$needs_reboot" = 1 ]; then
          echo "Kernel/initrd/modules changed; installing boot entry for $outPath..."
          ${nixos-rebuild} boot --store-path "$outPath"
          reboot_note="Rebooting in 1 minute (kernel/initrd/modules updated)"
        else
          echo "Activating $outPath..."
          ${nixos-rebuild} switch --store-path "$outPath"
          reboot_note="Switched live (no reboot needed)"
        fi

        summary="$(printf 'From: %s\nTo:   %s\n%s\n' "$current" "$outPath" "$reboot_note")"
        hc_ping "" "$summary"
        printf '%s' "$summary" | ${notifyBin} \
          --priority low \
          --tags white_check_mark \
          "[${config.networking.hostName}] System upgraded" || true

        if [ "$needs_reboot" = 1 ]; then
          echo "Scheduling reboot in 1 minute..."
          ${shutdown} -r +1
        fi
      '';
    };
  };
}
