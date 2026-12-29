{self, ...}: {
  flake.nixosModules.t3code = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.nixconf.t3code;
    t3code = self.packages.${pkgs.stdenv.hostPlatform.system}.t3code;
  in {
    options.nixconf.t3code = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable the headless T3 Code systemd user service.";
      };

      user = lib.mkOption {
        type = lib.types.str;
        default = "tim";
        description = "User account that runs the T3 Code user service.";
      };

      host = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "Bind address for `t3 serve`.";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 3773;
        description = "Bind port for `t3 serve`.";
      };

      memoryLow = lib.mkOption {
        type = lib.types.str;
        default = "768M";
        description = "MemoryLow protection propagated along the cgroup chain to t3code.service.";
      };
    };

    config = lib.mkIf cfg.enable {
      # Keep user@<uid>.service running at boot without an interactive login.
      users.users.${cfg.user}.linger = true;

      # Declarative equivalent of `t3 service protect`, sized for a shared homelab host:
      # cgroup v2 MemoryLow only reaches t3code.service if every ancestor grants it,
      # and user@.service must carry OOMScoreAdjust=-900 so unprivileged user units can inherit it.
      systemd.slices = {
        "user".sliceConfig.MemoryLow = cfg.memoryLow;
        "user-" = {
          overrideStrategy = "asDropin";
          sliceConfig.MemoryLow = cfg.memoryLow;
        };
        "system".sliceConfig.MemoryLow = lib.mkIf (config.services.openssh.enable || config.services.tailscale.enable) "512M";
      };

      systemd.services = {
        "user@".serviceConfig = {
          MemoryLow = cfg.memoryLow;
          OOMScoreAdjust = -900;
        };

        sshd = lib.mkIf config.services.openssh.enable {
          serviceConfig = {
            MemoryLow = "128M";
            OOMScoreAdjust = -900;
          };
        };

        tailscaled = lib.mkIf config.services.tailscale.enable {
          serviceConfig = {
            MemoryLow = "128M";
            OOMScoreAdjust = -900;
          };
        };
      };

      # Push coding agents (in transient user scopes) ahead of the T3 server for OOM kills.
      systemd.user.settings.Manager.DefaultOOMScoreAdjust = 200;

      systemd.user.slices."app".sliceConfig.MemoryLow = cfg.memoryLow;

      systemd.user.services.t3code = {
        description = "T3 Code headless server";
        after = lib.optional config.programs.ssh.startAgent "ssh-agent.service";
        wants = lib.optional config.programs.ssh.startAgent "ssh-agent.service";
        wantedBy = ["default.target"];

        # Omit NixOS's minimal defaultPath override so the server inherits systemd --user's
        # full profile PATH (/run/wrappers/bin, /run/current-system/sw/bin, etc.).
        path = lib.mkForce [];

        unitConfig = {
          ConditionUser = cfg.user;
          StartLimitIntervalSec = 300;
          StartLimitBurst = 5;
        };

        environment =
          {
            T3CODE_HOME = "%h/.t3";
            T3_BOOT_SERVICE_UNIT = "t3code.service";
          }
          // lib.optionalAttrs config.programs.ssh.startAgent {
            SSH_AUTH_SOCK = "%t/ssh-agent";
          };

        serviceConfig = {
          Type = "simple";
          WorkingDirectory = "%h";
          ExecStart = "${lib.getExe' t3code "t3"} serve --host ${lib.escapeShellArg cfg.host} --port ${toString cfg.port}";
          KillMode = "mixed";
          TimeoutStopSec = 90;
          OOMPolicy = "continue";
          Restart = "always";
          RestartSec = 5;
          CPUWeight = 1000;
          IOWeight = 1000;
          MemoryLow = cfg.memoryLow;
          OOMScoreAdjust = -900;
          ManagedOOMPreference = "avoid";
        };
      };
    };
  };
}
