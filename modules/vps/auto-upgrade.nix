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
    readlink = "${pkgs.coreutils}/bin/readlink";
  in {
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

      outPath="$(${nix} eval --refresh --raw "${flake}#nixosConfigurations.${config.networking.hostName}.config.system.build.toplevel.outPath")"
      current="$(${readlink} -f /run/current-system)"

      if [ "$outPath" = "$current" ]; then
        echo "System is already up to date ($current)."
        exit 0
      fi

      storeHash="''${outPath#/nix/store/}"
      storeHash="''${storeHash%%-*}"

      if ! ${curl} -fsI --connect-timeout 5 --max-time 15 "${cache}/''${storeHash}.narinfo" >/dev/null; then
        echo "Target $outPath is not cached on ${cache} yet; skipping upgrade."
        exit 0
      fi

      echo "Found cached target $outPath on ${cache}; fetching from binary caches..."
      ${nix-store} --realise "$outPath" --option max-jobs 0 --option fallback false

      echo "Activating $outPath..."
      ${nixos-rebuild} switch --store-path "$outPath"
    '';
  };
}
