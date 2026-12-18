{
  flake.nixosModules.homelab-proxy = {config, ...}: {
    # Expected key in secrets/hosts/<host>.yaml:
    #   cloudflare-acme-env: |
    #     CF_DNS_API_TOKEN=<cloudflare-zone-dns-edit-token>
    sops.secrets."cloudflare-acme-env" = {
      owner = "acme";
      mode = "0400";
    };

    security.acme = {
      acceptTerms = true;
      defaults.email = "tim.zechmeister03@gmail.com";
      certs."zechmeister.top" = {
        domain = "zechmeister.top";
        extraDomainNames = ["*.zechmeister.top"];
        dnsProvider = "cloudflare";
        dnsResolver = "1.1.1.1:53";
        environmentFile = config.sops.secrets."cloudflare-acme-env".path;
        group = config.services.nginx.group;
      };
    };

    services.nginx = {
      enable = true;
      recommendedProxySettings = true;
      recommendedTlsSettings = true;
      recommendedOptimisation = true;
      recommendedGzipSettings = true;

      # Reject requests with unknown Host headers.
      virtualHosts."_" = {
        default = true;
        useACMEHost = "zechmeister.top";
        addSSL = true;
        locations."/".return = "444";
      };
    };

    # Expose private HTTPS reverse proxy strictly on the Tailscale interface.
    networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = [
      80
      443
    ];
  };
}
