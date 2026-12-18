{self, ...}: {
  flake.nixosModules.homelab = {
    imports = [
      # Public (via Pangolin / Newt)
      self.nixosModules.newt
      self.nixosModules.gokapi
      self.nixosModules.immich
      # self.nixosModules.minecraft-server

      # Private (via Tailscale)
      self.nixosModules.tailscale
      self.nixosModules.homelab-proxy
      self.nixosModules.harmonia
      self.nixosModules.smb
      self.nixosModules.beszel
      self.nixosModules.paperless
    ];
  };
}
