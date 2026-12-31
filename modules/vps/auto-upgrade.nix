{
  flake.nixosModules.vps-auto-upgrade = {
    config,
    lib,
    pkgs,
    ...
  }: let
    upgradeScript = pkgs.writeShellApplication {
      name = "vps-auto-upgrade";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        config.systemd.package
        config.nix.package.out
        config.system.build.nixos-rebuild
      ];
      text = builtins.readFile ./_auto-upgrade.sh;
    };
  in {
    sops.secrets."healthchecks-update-url" = {
      owner = "root";
      mode = "0400";
    };

    # Only upgrade if optiplex3000's private Harmonia cache (over Tailscale) has
    # already built the exact target closure, and forbid local builds so the 2 GiB
    # VPS never OOMs.
    systemd.services.nixos-upgrade = {
      description = "NixOS Upgrade (cache-only from Harmonia)";
      after = ["network-online.target" "tailscaled.service"];
      wants = ["network-online.target" "tailscaled.service"];
      restartIfChanged = false;
      unitConfig.X-StopOnRemoval = false;

      environment =
        config.nix.envVars
        // {
          HOME = "/root";
          HOST = config.networking.hostName;
          FLAKE = "github:zimtechmeister/nixconf";
          CACHE = "https://harmonia.zechmeister.top";
          HC_URL_PATH = config.sops.secrets."healthchecks-update-url".path;
          NOTIFY_BIN = config.nixconf.monitoring.notifyBin;
        };

      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe upgradeScript;
        # Keep weekly nix eval below critical VPS services (pangolin, traefik, crowdsec).
        OOMScoreAdjust = 500;
        Nice = 19;
        IOSchedulingClass = "idle";
        MemoryHigh = "1G";
      };
    };

    systemd.timers.nixos-upgrade = {
      description = "Weekly NixOS cache-only upgrade";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "Sun *-*-* 04:00:00";
        RandomizedDelaySec = "30min";
        Persistent = true;
      };
    };
  };
}
