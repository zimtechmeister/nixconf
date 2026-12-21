{
  flake.nixosModules.newt = {
    config,
    lib,
    ...
  }: {
    sops.secrets."newt-secret" = {
      restartUnits = ["newt.service"];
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
          lib.optionalAttrs config.services.gokapi.enable {
            gokapi = {
              name = "gokapi";
              mode = "http";
              full-domain = "gokapi.zechmeister.top";
              ssl = true;
              enabled = true;
              auth.sso-enabled = false;
              targets = [
                {
                  method = "http";
                  hostname = "127.0.0.1";
                  port = config.services.gokapi.environment.GOKAPI_PORT;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          }
          // lib.optionalAttrs config.services.immich.enable {
            immich = {
              name = "immich";
              mode = "http";
              full-domain = "immich.zechmeister.top";
              ssl = true;
              enabled = true;
              auth.sso-enabled = false;
              targets = [
                {
                  method = "http";
                  hostname = "127.0.0.1";
                  port = config.services.immich.port;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          }
          // lib.optionalAttrs config.services.madeira-map.enable {
            madeira-map = {
              name = "madeira-map";
              mode = "http";
              full-domain = "madeira.zechmeister.top";
              ssl = true;
              enabled = true;
              auth.sso-enabled = false;
              targets = [
                {
                  method = "http";
                  hostname = "127.0.0.1";
                  port = config.services.madeira-map.port;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          }
          // lib.optionalAttrs (config.services.minecraft-servers.enable or false) {
            minecraft = {
              name = "minecraft";
              mode = "tcp";
              proxy-port = 25565;
              enabled = true;
              targets = [
                {
                  hostname = "127.0.0.1";
                  port = 25565;
                  enabled = true;
                  priority = 100;
                }
              ];
            };
          };
      };
    };
  };
}
