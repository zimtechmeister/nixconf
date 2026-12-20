{
  flake.nixosModules.gokapi = {
    # First-time setup: visit https://gokapi.zechmeister.top/setup after deploying
    # to create the admin account and initialize /var/lib/gokapi/config/config.json.
    services.gokapi = {
      enable = true;
      environment = {
        GOKAPI_PORT = 53842;
        GOKAPI_TRUSTED_PROXIES = "127.0.0.1";
      };
      settings = {
        ServerUrl = "https://gokapi.zechmeister.top/";
      };
    };

    # Upstream's services.gokapi module enables DynamicUser (read-only /) without
    # WorkingDirectory, while Gokapi's /setup defaults SQLite to a relative path
    # (e.g. ./data/gokapi.sqlite), causing "mkdir data: read-only file system".
    systemd.services.gokapi.serviceConfig.WorkingDirectory = "%S/gokapi";
  };
}
