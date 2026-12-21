{inputs, ...}: {
  flake.nixosModules.madeira-map = {config, ...}: {
    imports = [inputs.madeira-map.nixosModules.default];

    sops.secrets."madeira-carto-api-key" = {
      restartUnits = ["madeira-map.service"];
    };

    services.madeira-map = {
      enable = true;
      host = "127.0.0.1";
      port = 3000;
      openFirewall = false;
      ifcnRefreshMinutes = 15;
      cartoApiKeyFile = config.sops.secrets."madeira-carto-api-key".path;
    };
  };
}
