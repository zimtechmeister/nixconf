{self, ...}: {
  flake.nixosModules.homelab = {
    imports = [
      # Public (via Pangolin / Newt)
      self.nixosModules.newt
      self.nixosModules.gokapi
      self.nixosModules.immich
      self.nixosModules.madeira-map
      # self.nixosModules.minecraft-server

      # Private (via Tailscale, enabled via base)
      self.nixosModules.homelab-proxy
      self.nixosModules.harmonia
      self.nixosModules.smb
      self.nixosModules.beszel
      self.nixosModules.paperless
      self.nixosModules.actual
      self.nixosModules.karakeep
      self.nixosModules.t3code
    ];
  };
}
