{
  flake.nixosModules.ssh = {
    config,
    lib,
    ...
  }: let
    cfg = config.nixconf.ssh;
  in {
    options.nixconf.ssh.onDemand = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Keep sshd configured for on-demand use (`sudo systemctl start sshd`) without starting sshd or fail2ban at boot.";
    };

    config = {
      programs.ssh = {
        startAgent = lib.mkDefault true;
        extraConfig = ''
          AddKeysToAgent yes
        '';
      };

      services.fail2ban.enable = lib.mkDefault (!cfg.onDemand);

      services.openssh = {
        enable = true;
        settings = {
          PermitRootLogin = "no";
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
          X11Forwarding = false;
          MaxAuthTries = 3;
          AllowUsers = ["tim"];
        };
      };

      systemd.services.sshd.wantedBy = lib.mkIf cfg.onDemand (lib.mkForce []);
    };
  };
}
