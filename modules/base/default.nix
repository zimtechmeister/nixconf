{self, ...}: {
  flake.nixosModules.base = {
    imports = [
      self.nixosModules.system
      self.nixosModules.fwupd
      self.nixosModules.nix
      self.nixosModules.base-packages
      self.nixosModules.secrets
      self.nixosModules.shell
      self.nixosModules.ssh
      self.nixosModules.users
      self.nixosModules.zoxide
      self.nixosModules.zram
    ];
  };

  flake.nixosModules.workstation = {
    imports = [
      self.nixosModules.base
      self.nixosModules.atuin
      self.nixosModules.direnv
      self.nixosModules.git
      self.nixosModules.home-manager
      self.nixosModules.nix-workstation
      self.nixosModules.workstation-packages
      self.nixosModules.stylix
      self.nixosModules.television
    ];
  };
}
