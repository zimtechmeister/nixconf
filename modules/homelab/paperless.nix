{
  flake.nixosModules.paperless = {config, ...}: let
    paperlessCfg = config.services.paperless;
  in {
    # Expected key in secrets/hosts/<host>.yaml:
    #   paperless-admin-pass: "<strong-password>"
    sops.secrets."paperless-admin-pass" = {
      owner = "paperless";
      mode = "0400";
    };

    services.paperless = {
      enable = true;
      dataDir = "/srv/smb/paperless/data";
      mediaDir = "/srv/smb/paperless/media";
      consumptionDir = "/srv/smb/paperless/consume";
      passwordFile = config.sops.secrets."paperless-admin-pass".path;
      settings = {
        PAPERLESS_TIME_ZONE = "Europe/Berlin";
        PAPERLESS_OCR_LANGUAGE = "deu+eng";
        PAPERLESS_ACCOUNT_SESSION_REMEMBER = "True";
        PAPERLESS_FILENAME_FORMAT = "{{ created_year }}/{{ doc_pk }}_{{ title }}";
        PAPERLESS_CONSUMER_POLLING = 300;
        PAPERLESS_URL = "https://paperless.zechmeister.top";
        PAPERLESS_USE_X_FORWARD_HOST = true;
        PAPERLESS_USE_X_FORWARD_PORT = true;
        PAPERLESS_PROXY_SSL_HEADER = ["HTTP_X_FORWARDED_PROTO" "https"];
      };
      exporter = {
        enable = true;
        directory = "/srv/smb/paperless/export";
        onCalendar = "weekly";
      };
    };

    services.nginx.virtualHosts."paperless.zechmeister.top" = {
      useACMEHost = "zechmeister.top";
      forceSSL = true;
      extraConfig = ''
        client_max_body_size 100m;
      '';
      locations."/" = {
        proxyPass = "http://${paperlessCfg.address}:${toString paperlessCfg.port}";
        proxyWebsockets = true;
      };
    };
  };
}
