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
    readlink = "${pkgs.coreutils}/bin/readlink";
    tr = "${pkgs.coreutils}/bin/tr";
    hcUrlPath = config.sops.secrets."healthchecks-update-url".path;
    netrcFile = config.sops.templates."harmonia-netrc".path;
    notifyBin = config.nixconf.monitoring.notifyBin;
  in {
    sops.secrets."healthchecks-update-url" = {
      owner = "root";
      mode = "0400";
    };

    system.autoUpgrade = {
      enable = true;
      inherit flake;
      dates = "04:00";
      randomizedDelaySec = "30min";
      persistent = true;
      allowReboot = false;
    };

    # Only upgrade if optiplex3000's Harmonia cache has already built the exact
    # target closure, and forbid local builds so the 2 GiB VPS never OOMs.
    systemd.services.nixos-upgrade.script = lib.mkForce ''
      set -euo pipefail

      hc_url=""
      if [ -r "${hcUrlPath}" ]; then
        hc_url="$(${tr} -d '\r\n' < "${hcUrlPath}")"
      fi

      hc_ping() {
        local suffix="''${1:-}"
        local body="''${2:-}"
        [ -n "$hc_url" ] || return 0
        if [ -n "$body" ]; then
          printf '%s' "$body" | ${curl} -fsS --connect-timeout 5 --max-time 15 --retry 3 --data-binary @- "''${hc_url}''${suffix}" >/dev/null || true
        else
          ${curl} -fsS --connect-timeout 5 --max-time 15 --retry 3 "''${hc_url}''${suffix}" >/dev/null || true
        fi
      }

      on_exit() {
        local rc=$?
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

      if [ "$outPath" = "$current" ]; then
        echo "System is already up to date ($current)."
        hc_ping "" "Already up to date ($current)"
        exit 0
      fi

      storeHash="''${outPath#/nix/store/}"
      storeHash="''${storeHash%%-*}"

      if ! ${curl} -fsI --netrc-file "${netrcFile}" --connect-timeout 5 --max-time 15 "${cache}/''${storeHash}.narinfo" >/dev/null; then
        echo "Target $outPath is not cached on ${cache} yet; skipping upgrade."
        msg="Target $outPath was not cached on ${cache} yet; skipping upgrade."
        hc_ping "" "$msg"
        printf '%s\n' "$msg" | ${notifyBin} \
          --priority default \
          --tags warning \
          "[${config.networking.hostName}] Upgrade skipped (not cached)" || true
        exit 0
      fi

      echo "Found cached target $outPath on ${cache}; fetching from binary caches..."
      ${nix-store} --realise "$outPath" --option max-jobs 0 --option fallback false

      echo "Activating $outPath..."
      ${nixos-rebuild} switch --store-path "$outPath"

      summary="$(printf 'From: %s\nTo:   %s\n' "$current" "$outPath")"
      hc_ping "" "$summary"
      printf '%s' "$summary" | ${notifyBin} \
        --priority low \
        --tags white_check_mark \
        "[${config.networking.hostName}] System upgraded" || true
    '';
  };
}
