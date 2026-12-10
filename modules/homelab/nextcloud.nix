{
  flake.nixosModules.nextcloud = {
    pkgs,
    config,
    lib,
    ...
  }: {
    # Note: In NixOS 26.05+, adminuser/adminpassFile were removed.
    # Create an admin user after installation with:
    #   nextcloud-occ user:add <username>
    #   nextcloud-occ group:adduser admin <username>

    services = {
      nextcloud = {
        enable = true;
        # need to manually increment with new nextcloud versions
        package = pkgs.nextcloud35;
        hostName = "localhost";
        https = false;
        configureRedis = true;
        maxUploadSize = "1G";
        # Storage path of nextcloud
        # home = "/var/lib/nextcloud";
        config = {
          dbtype = "sqlite";
        };
        settings = {
          default_phone_region = "DE";
          trusted_domains = [
            "nextcloud.timzechmeister.de"
            "192.168.0.3"
            "localhost"
          ];
          # Disable external storage by default for security
          # "allow_local_remote_servers" = false;
        };
      };
    };
  };
}
