{
  flake.nixosModules.paperless = {config, ...}: {
    # Before enabling this module in homelab/default.nix, add to secrets/hosts/<host>.yaml:
    #   paperless-admin-pass: "<strong-password>"
    #   paperless-env: |
    #     PAPERLESS_SECRET_KEY=<random-64-char-secret>
    sops.secrets."paperless-admin-pass" = {
      owner = "paperless";
      mode = "0400";
    };
    sops.secrets."paperless-env" = {
      owner = "paperless";
      mode = "0400";
      restartUnits = ["paperless-web.service" "paperless-consumer.service" "paperless-scheduler.service" "paperless-task-queue.service"];
    };

    services.paperless = {
      enable = true;
      passwordFile = config.sops.secrets."paperless-admin-pass".path;
      environmentFile = config.sops.secrets."paperless-env".path;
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
        directory = "/var/lib/paperless/export";
        onCalendar = "weekly";
      };
    };
  };
}
