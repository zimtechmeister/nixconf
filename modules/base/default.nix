{self, ...}: {
  flake.nixosModules.base = {
    imports = [
      self.nixosModules.system
      self.nixosModules.atuin
      self.nixosModules.direnv
      self.nixosModules.fwupd
      self.nixosModules.git
      self.nixosModules.ncro
      self.nixosModules.nix
      self.nixosModules.base-packages
      self.nixosModules.secrets
      self.nixosModules.shell
      self.nixosModules.ssh
      self.nixosModules.tailscale
      self.nixosModules.users
      self.nixosModules.zoxide
      self.nixosModules.zram
    ];
  };
}
