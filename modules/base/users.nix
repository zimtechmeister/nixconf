{
  flake.nixosModules.users = {
    config,
    lib,
    ...
  }: {
    security.sudo.execWheelOnly = true;

    users.mutableUsers = lib.mkDefault false;

    users.users = {
      "tim" = {
        isNormalUser = true;
        description = "tim";
        extraGroups =
          ["wheel"]
          ++ lib.optional config.networking.networkmanager.enable "networkmanager";
        hashedPasswordFile = config.sops.secrets."tim-password-hash".path;
        openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJLOQ37NzU1kJ7ZIgl1t03/z7uiQ0kQ969hQ7U5nY9bY desktop"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM9wmhtXaBDDL88/DW/yzjX2Hf37kRwWgpTFjxlg+cgL tim@t480"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF/oMbgWARPz3y6PY0cp/amW9F8sApY61fMrCAIT0crh tim@optiplex3000"
        ];
      };
      "root" = {
        hashedPasswordFile = config.sops.secrets."root-password-hash".path;
        # NOTE: when using nixos-anywhere
        # openssh.authorizedKeys.keys = [
        #   "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJLOQ37NzU1kJ7ZIgl1t03/z7uiQ0kQ969hQ7U5nY9bY desktop"
        # ];
      };
    };
  };
}
