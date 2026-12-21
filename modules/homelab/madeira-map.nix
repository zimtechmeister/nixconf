{inputs, ...}: {
  flake.nixosModules.madeira-map = {
    imports = [inputs.madeira-map.nixosModules.default];

    services.madeira-map = {
      enable = true;
      host = "127.0.0.1";
      port = 3000;
      openFirewall = false;
      ifcnRefreshMinutes = 15;
    };
  };
}
