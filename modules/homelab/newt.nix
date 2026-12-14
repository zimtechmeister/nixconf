{
  flake.nixosModules.newt = {
    config,
    lib,
    ...
  }: {
    sops.secrets."newt-secret" = {
      sopsFile = ../../secrets/hosts/optiplex3000.yaml;
    };

    services.newt = {
      enable = true;
      settings = {
        endpoint = "https://pangolin.zechmeister.top";
      };
      environmentFile = config.sops.secrets."newt-secret".path;

      # Declarative Pangolin Blueprint (continuously synced by Newt).
      # Omitting `site` on targets automatically binds them to this Newt site,
      # keeping the config portable across fresh Pangolin installs.
      # Note: Pangolin blueprints only create/update resources; removed entries
      # must still be deleted manually in the Pangolin dashboard.
      blueprint = {
        public-resources =
          lib.optionalAttrs config.services.nextcloud.enable {
            nextcloud = {
              name = "nextcloud";
              mode = "http";
              full-domain = config.services.nextcloud.hostName;
              ssl = true;
              enabled = true;
              auth.sso-enabled = false;
              targets = [
                {
                  method = "http";
                  hostname = "127.0.0.1";
                  port = 80;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          }
          // lib.optionalAttrs config.services.beszel.hub.enable {
            beszel = {
              name = "beszel";
              mode = "http";
              full-domain = "beszel.zechmeister.top";
              ssl = true;
              enabled = true;
              auth.sso-enabled = false;
              targets = [
                {
                  method = "http";
                  hostname = "127.0.0.1";
                  port = config.services.beszel.hub.port;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          }
          // lib.optionalAttrs config.services.harmonia.cache.enable {
            harmonia = {
              name = "harmonia";
              mode = "http";
              full-domain = "harmonia.zechmeister.top";
              ssl = true;
              enabled = true;
              auth.sso-enabled = false;
              targets = [
                {
                  method = "http";
                  hostname = "127.0.0.1";
                  port = 5000;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          }
          # Uncomment once Immich is initialized and ready to expose:
          # // lib.optionalAttrs config.services.immich.enable {
          #   immich = {
          #     name = "immich";
          #     mode = "http";
          #     full-domain = "immich.zechmeister.top";
          #     ssl = true;
          #     enabled = true;
          #     auth.sso-enabled = false;
          #     targets = [
          #       {
          #         method = "http";
          #         hostname = "127.0.0.1";
          #         port = config.services.immich.port;
          #         enabled = true;
          #         priority = 100;
          #       }
          #     ];
          #   };
          # }
          ;
      };
    };
  };
}
