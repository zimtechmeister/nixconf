{
  flake.nixosModules.karakeep = {config, ...}: let
    karakeepEnv = config.services.karakeep.extraEnvironment;
  in {
    # Expected key in secrets/hosts/<host>.yaml:
    #   karakeep-env: |
    #     OPENAI_API_KEY=<gemini-api-key>
    sops.secrets."karakeep-env" = {
      owner = "karakeep";
      mode = "0400";
    };

    # First-time setup: visit https://karakeep.zechmeister.top after deploying
    # to create your account.
    services.karakeep = {
      enable = true;
      environmentFile = config.sops.secrets."karakeep-env".path;
      extraEnvironment = {
        HOSTNAME = "127.0.0.1";
        PORT = "3001";
        NEXTAUTH_URL = "https://karakeep.zechmeister.top";
        DISABLE_NEW_RELEASE_CHECK = "true";
        OPENAI_BASE_URL = "https://generativelanguage.googleapis.com/v1beta/openai";
        INFERENCE_TEXT_MODEL = "gemini-3.5-flash-lite";
        INFERENCE_IMAGE_MODEL = "gemini-3.5-flash-lite";
      };
    };

    # Next.js standalone exits with 143 (128 + SIGTERM) on normal stop/restart,
    # which would otherwise trigger OnFailure= ntfy alerts during deploys.
    systemd.services.karakeep-web.serviceConfig.SuccessExitStatus = [143];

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
