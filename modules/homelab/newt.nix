{
  flake.nixosModules.newt = {config, ...}: {
    sops.secrets."newt-secret" = {
      sopsFile = ../../secrets/hosts/optiplex3000.yaml;
    };

    services.newt = {
      enable = true;
      settings = {
        endpoint = "https://pangolin.zechmeister.top";
      };
      environmentFile = config.sops.secrets."newt-secret".path;
    };
  };
}
