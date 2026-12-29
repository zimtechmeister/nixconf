{
  flake.nixosModules.crowdsec = {config, ...}: let
    dataDir = config.services.crowdsec.settings.config.config_paths.data_dir;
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
      };
    };

    # Kernel-level nftables bouncer drops banned IPs before traffic hits
    # Traefik, Gerbil, or SSH. Automatically registers its own LAPI key.
    services.crowdsec-firewall-bouncer = {
      enable = true;
      registerBouncer.enable = true;
    };

    # WORKAROUND(crowdsec-bouncer-nftables-order): Order crowdsec-firewall-bouncer after nftables.service to avoid a boot race
    # Upstream: https://github.com/NixOS/nixpkgs/issues/476253
    # Added: 2026-12-29
    # Remove when: Upstream nixpkgs crowdsec-firewall-bouncer module orders itself after nftables.service
    systemd.services.crowdsec-firewall-bouncer.after = ["nftables.service"];
  };
}
