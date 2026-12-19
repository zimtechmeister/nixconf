{
  flake.nixosModules.actual = {config, ...}: let
    actualCfg = config.services.actual.settings;
  in {
    # First-time setup: visit https://actual.zechmeister.top after deploying
    # to set the server password.
    services.actual = {
      enable = true;
      openFirewall = false;
      settings = {
        hostname = "127.0.0.1";
        port = 5006;
      };
    };

    services.nginx.virtualHosts."actual.zechmeister.top" = {
      useACMEHost = "zechmeister.top";
      forceSSL = true;
      extraConfig = ''
        client_max_body_size 50m;
      '';
      locations."/" = {
        proxyPass = "http://${actualCfg.hostname}:${toString actualCfg.port}";
        proxyWebsockets = true;
      };
    };
  };
}
