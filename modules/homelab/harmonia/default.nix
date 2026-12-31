{self, ...}: {
  flake.nixosModules.harmonia = {
    config,
    lib,
    options,
    pkgs,
    ...
  }: let
    cfg = config.nixconf.flakeUpdater;
    useNcro = (options.services ? ncro) && config.services.ncro.enable;
    system = pkgs.stdenv.hostPlatform.system;
    githubKnownHosts = pkgs.writeText "github-known-hosts" ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    '';

    flakeUpdaterScript = pkgs.writeShellApplication {
      name = "nixconf-flake-update";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.gnutar
        pkgs.xz.bin
        pkgs.gzip
        pkgs.gitMinimal
        pkgs.openssh
        pkgs.jq
        pkgs.gh
        pkgs.tack
        pkgs.util-linux
        config.systemd.package
        config.nix.package.out
      ];
      text = builtins.readFile ./_flake-updater.sh;
    };

    harmoniaDeployScript = pkgs.writeShellApplication {
      name = "harmonia-deploy";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.gnutar
        pkgs.xz.bin
        pkgs.gzip
        pkgs.gitMinimal
        pkgs.openssh
        config.systemd.package
        config.nix.package.out
        config.system.build.nixos-rebuild
      ];
      text = builtins.readFile ./_deploy.sh;
    };
  in {
    options.nixconf.flakeUpdater = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable weekly tack pins update, local CI verification, and automatic T3 Code autofix threads on failure.";
      };

      schedule = lib.mkOption {
        type = lib.types.str;
        default = "Sun *-*-* 02:30:00";
        description = "Systemd OnCalendar schedule for the weekly tack pins update and verification run.";
      };

      hosts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = ["optiplex3000" "vps" "t480" "tower"];
        description = "NixOS host configurations to build during weekly verification (and warm in Harmonia).";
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
          # Lower advertised priority than cache.nixos.org (40) and Cachix (41) so non-ncro
          # clients (e.g. vps) pull stock nixpkgs from CDN and only fetch custom/unfree paths here.
          priority = 50;
          workers = 8;
        };
      };

      services.nginx.upstreams.harmonia = {
        servers."127.0.0.1:5000" = {};
        extraConfig = ''
          keepalive 32;
        '';
      };

      services.nginx.virtualHosts."harmonia.zechmeister.top" = {
        useACMEHost = "zechmeister.top";
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://harmonia";
          extraConfig = ''
            proxy_buffering off;
            proxy_http_version 1.1;
            proxy_set_header Connection "";
          '';
        };
      };

      # Trust desktop binary caches so optiplex3000 can verify tower/t480 and desktop packages
      # without compiling Hyprland/Noctalia from source.
      services.ncro.settings.upstreams = lib.mkIf (cfg.enable && useNcro) [
        {
          url = "https://hyprland.cachix.org";
          priority = 20;
          public_key = "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=";
          on_unavailable = "skip";
        }
        {
          url = "https://noctalia.cachix.org";
          priority = 20;
          public_key = "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4=";
          on_unavailable = "skip";
        }
      ];

      nix.settings = lib.mkIf (cfg.enable && !useNcro) {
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

      # Weekly pins updater & local CI:
      # Updates .tack pins, builds all active hosts + custom packages (warming & GC-rooting
      # Harmonia), pushes .tack to master when green, or kicks off a T3 Code worktree thread
      # on optiplex3000 to fix failures and open a verified green PR.
      systemd.services.nixconf-flake-update = lib.mkIf cfg.enable {
        description = "Weekly nixconf tack pins update, local CI verification, and T3 autofix";
        after = ["network-online.target"];
        wants = ["network-online.target"];
        restartIfChanged = false;
        unitConfig.X-StopOnRemoval = false;

        environment =
          config.nix.envVars
          // {
            HOME = "/root";
            HOST = config.networking.hostName;
            PROJECT_DIR = cfg.projectDir;
            T3_USER = cfg.t3User;
            T3_HOME = config.users.users.${cfg.t3User}.home;
            HOSTS_CSV = lib.concatStringsSep "," cfg.hosts;
            T3_PROVIDER = lib.optionalString (cfg.t3Provider != null) cfg.t3Provider;
            T3_MODEL = lib.optionalString (cfg.t3Model != null) cfg.t3Model;
            CHECK_WORKAROUNDS_UPSTREAM =
              if cfg.checkWorkaroundsUpstream
              then "1"
              else "0";
            DEPLOY_KEY = config.sops.secrets."github-deploy-key".path;
            GITHUB_KNOWN_HOSTS = "${githubKnownHosts}";
            NOTIFY_BIN = config.nixconf.monitoring.notifyBin;
            CI_VERIFY_BIN = lib.getExe self.packages.${system}.ci-verify;
            CHECK_WORKAROUNDS_BIN = lib.getExe self.packages.${system}.check-workarounds;
            T3_BIN = lib.getExe' self.packages.${system}.t3code "t3";
          };

        serviceConfig = {
          Type = "oneshot";
          StateDirectory = "harmonia-updater";
          StateDirectoryMode = "0755";
          OOMScoreAdjust = 300;
          ExecStart = lib.getExe flakeUpdaterScript;
        };
      };

      systemd.timers.nixconf-flake-update = lib.mkIf cfg.enable {
        description = "Weekly nixconf tack pins update and verification";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = cfg.schedule;
          RandomizedDelaySec = "15min";
          Persistent = true;
        };
      };

      # Weekly host deployment: pulls the already-verified master branch (no separate pin update),
      # builds optiplex3000 (+ vps closure via extraDependencies, warming Harmonia), activates,
      # and reboots if kernel/initrd/modules changed.
      systemd.services.harmonia-deploy = {
        description = "Pull nixconf master, build & activate optiplex3000 (+ vps cache)";
        after = ["network-online.target" "nixconf-flake-update.service"];
        wants = ["network-online.target"];
        restartIfChanged = false;
        unitConfig.X-StopOnRemoval = false;

        environment =
          config.nix.envVars
          // {
            HOME = "/root";
            HOST = config.networking.hostName;
            HC_URL_PATH = config.sops.secrets."healthchecks-update-url".path;
            DEPLOY_KEY = config.sops.secrets."github-deploy-key".path;
            GITHUB_KNOWN_HOSTS = "${githubKnownHosts}";
          };

        serviceConfig = {
          Type = "oneshot";
          StateDirectory = "harmonia-updater";
          StateDirectoryMode = "0755";
          OOMScoreAdjust = 300;
          ExecStart = lib.getExe harmoniaDeployScript;
        };
      };

      systemd.timers.harmonia-deploy = {
        description = "Weekly nixconf deployment and Harmonia cache build";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnCalendar = "Sun *-*-* 03:15:00";
          RandomizedDelaySec = "15min";
          Persistent = true;
        };
      };
    };
  };
}
