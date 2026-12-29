{
  flake.nixosModules.newt = {
    config,
    lib,
    ...
  }: let
    mkHttpResource = {
      name,
      subdomain ? name,
      port,
    }: {
      inherit name;
      mode = "http";
      full-domain = "${subdomain}.zechmeister.top";
      ssl = true;
      enabled = true;
      auth.sso-enabled = false;
      targets = [
        {
          method = "http";
          hostname = "127.0.0.1";
          inherit port;
          enabled = true;
          priority = 100;
        }
      ];
    };
  in {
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
            gokapi = mkHttpResource {
              name = "gokapi";
              port = config.services.gokapi.environment.GOKAPI_PORT;
            };
          }
          // lib.optionalAttrs config.services.immich.enable {
            immich = mkHttpResource {
              name = "immich";
              port = config.services.immich.port;
            };
          }
          // lib.optionalAttrs config.services.madeira-map.enable {
            madeira-map = mkHttpResource {
              name = "madeira-map";
              subdomain = "madeira";
              port = config.services.madeira-map.port;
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
