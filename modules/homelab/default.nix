{self, ...}: {
  flake.nixosModules.homelab = {
    imports = [
      self.nixosModules.beszel
      self.nixosModules.harmonia
      self.nixosModules.immich
      self.nixosModules.newt
      self.nixosModules.nextcloud

      # self.nixosModules.minecraft-server
      # self.nixosModules.paperless
    ];
  };

  flake.nixosModules.default-homelab = self.nixosModules.homelab;
}
