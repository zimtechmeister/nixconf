{
  flake.nixosModules.crowdsec = {
    config,
    lib,
    ...
  }: let
    dataDir = config.services.crowdsec.settings.config.config_paths.data_dir;
    vpsSelfIps = map (cidr: lib.head (lib.splitString "/" cidr)) (
      config.systemd.network.networks."10-wan".address or []
    );
  in {
    # CrowdSec replaces fail2ban on the VPS to avoid overlapping IPS/firewall
    # management on a 2 GiB host.
    services.fail2ban.enable = false;

    services.crowdsec = {
      enable = true;
      autoUpdateService = true;
      # Required for the DynamicUser unit to read systemd-journal directly.
      extraGroups = ["systemd-journal"];

      hub.collections = [
        "crowdsecurity/linux"
        "crowdsecurity/traefik"
        "crowdsecurity/http-cve"
      ];

      settings = {
        # Auto-register with CrowdSec Central API to receive the Community Blocklist.
        config.api.server.online_client.credentials_path = "${dataDir}/online_api_credentials.yaml";

        acquisitions = [
          {
            source = "journalctl";
            journalctl_filter = ["_SYSTEMD_UNIT=sshd.service"];
            labels.type = "syslog";
          }
          {
            source = "journalctl";
            journalctl_filter = ["_SYSTEMD_UNIT=traefik.service"];
            # Must be "syslog" so crowdsecurity/syslog-logs strips the systemd
            # header before crowdsecurity/traefik-logs parses the JSON payload.
            labels.type = "syslog";
          }
        ];

        parsers.s02Enrich = [
          {
            name = "local/vps-self-whitelist";
            description = "Whitelist the VPS own public IPs (e.g. auto-upgrade fetching from Harmonia)";
            whitelist = {
              reason = "VPS own public addresses";
              ip = vpsSelfIps;
            };
          }
          {
            name = "local/harmonia-narinfo-404-whitelist";
            description = "Prevent Nix binary cache misses (.narinfo 404s) from triggering http-probing bans";
            filter = "evt.Meta.service == 'http' && evt.Meta.log_type in ['http_access-log', 'http_error-log']";
            whitelist = {
              reason = "Nix substituter cache misses on Harmonia";
              expression = [
                "evt.Meta.target_fqdn == 'harmonia.zechmeister.top' && evt.Meta.http_status == '404' && evt.Meta.http_verb in ['GET', 'HEAD'] && evt.Meta.http_path endsWith '.narinfo'"
              ];
            };
          }
        ];
      };
    };

    # Kernel-level nftables bouncer drops banned IPs before traffic hits
    # Traefik, Gerbil, or SSH. Automatically registers its own LAPI key.
    services.crowdsec-firewall-bouncer = {
      enable = true;
      registerBouncer.enable = true;
    };

    # Avoid boot race with nftables initialization (NixOS/nixpkgs#476253).
    systemd.services.crowdsec-firewall-bouncer.after = ["nftables.service"];
  };
}
