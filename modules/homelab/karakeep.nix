{
  flake.nixosModules.karakeep = {config, ...}: let
    karakeepEnv = config.services.karakeep.extraEnvironment;
  in {
    # First-time setup: visit https://karakeep.zechmeister.top after deploying
    # to create your account.
    services.karakeep = {
      enable = true;
      extraEnvironment = {
        HOSTNAME = "127.0.0.1";
        PORT = "3001";
        NEXTAUTH_URL = "https://karakeep.zechmeister.top";
        DISABLE_NEW_RELEASE_CHECK = "true";
      };
    };

    services.nginx.virtualHosts."karakeep.zechmeister.top" = {
      useACMEHost = "zechmeister.top";
      forceSSL = true;
      extraConfig = ''
        client_max_body_size 100m;
      '';
      locations."/" = {
        proxyPass = "http://${karakeepEnv.HOSTNAME}:${karakeepEnv.PORT}";
        proxyWebsockets = true;
      };
    };
  };
}
