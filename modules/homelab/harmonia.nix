{self, ...}: {
  flake.nixosModules.harmonia = {config, ...}: {
    # Serve optiplex3000's Nix store as a binary cache (socket-activated, auto-signed),
    # exposed via Pangolin/newt at https://harmonia.zechmeister.top.
    services.harmonia.cache = {
      enable = true;
      signKeyPaths = [config.sops.secrets."nix-signing-key".path];
      settings = {
        bind = "127.0.0.1:5000";
        priority = 30;
      };
    };

    # Build and GC-root the vps closure on optiplex3000 so vps can pull everything
    # (including unfree packages like pangolin enterprise) straight from Harmonia.
    system.extraDependencies = [
      self.nixosConfigurations.vps.config.system.build.toplevel
    ];
  };
}
