{
  flake.nixosModules.ssh = {lib, ...}: {
    programs.ssh = {
      startAgent = lib.mkDefault true;
      extraConfig = ''
        AddKeysToAgent yes
      '';
    };
    services.fail2ban = {
      enable = true;
    };
    services.openssh = {
      enable = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        AllowUsers = ["tim"];
      };
    };
  };
}
