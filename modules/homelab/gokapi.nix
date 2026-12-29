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

    # WORKAROUND(gokapi-working-directory): Set WorkingDirectory=%S/gokapi so Gokapi's relative SQLite path works under DynamicUser
    # Upstream: none — upstream nixpkgs services.gokapi enables DynamicUser without WorkingDirectory
    # Added: 2026-12-29
    # Remove when: Upstream nixpkgs services.gokapi sets WorkingDirectory or configures an absolute SQLite path by default
    systemd.services.gokapi.serviceConfig.WorkingDirectory = "%S/gokapi";
  };
}
