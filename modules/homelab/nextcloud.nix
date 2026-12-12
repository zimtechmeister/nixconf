{
  flake.nixosModules.nextcloud = {pkgs, ...}: {
    # Note: In NixOS 26.05+, adminuser/adminpassFile were removed.
    # Create an admin user after installation with:
    #   nextcloud-occ user:add <username>
    #   nextcloud-occ group:adduser admin <username>

    services = {
      nextcloud = {
        enable = true;
        # need to manually increment with new nextcloud versions
        package = pkgs.nextcloud35;
        hostName = "nextcloud.zechmeister.top";
        https = true;
        configureRedis = true;
        maxUploadSize = "1G";
        # Storage path of nextcloud
        # home = "/var/lib/nextcloud";
        config = {
          dbtype = "sqlite";
        };
        settings = {
          default_phone_region = "DE";
          overwriteprotocol = "https";
          "overwrite.cli.url" = "https://nextcloud.zechmeister.top";
          trusted_proxies = [
            "127.0.0.1"
            "::1"
          ];
          trusted_domains = [
            "192.168.0.3"
            "localhost"
          ];
          # Disable external storage by default for security
          # "allow_local_remote_servers" = false;
        };
      };

      nginx.virtualHosts."nextcloud.zechmeister.top".serverAliases = [
        "192.168.0.3"
        "localhost"
      ];
    };
  };
}
