{
  flake.nixosModules.ssh = {lib, ...}: {
    programs.ssh = {
      startAgent = lib.mkDefault true;
      extraConfig = ''
        AddKeysToAgent yes
      '';
    };
    services.fail2ban = {
      enable = lib.mkDefault true;
    };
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
  };
}
