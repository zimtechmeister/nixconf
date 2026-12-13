{
  flake.nixosModules.pangolin = {
    config,
    pkgs,
    ...
  }: {
    sops.secrets."pangolin-env" = {
      sopsFile = ../../secrets/hosts/vps.yaml;
    };

    services.pangolin = {
      enable = true;
      package = pkgs.fosrl-pangolin.override {
        edition = "enterprise";
      };
      baseDomain = "zechmeister.top";
      dashboardDomain = "pangolin.zechmeister.top";
      letsEncryptEmail = "tim.zechmeister03@gmail.com";
      openFirewall = true;
      environmentFile = config.sops.secrets."pangolin-env".path;

      # Optional: enable wildcard certs via Cloudflare DNS-01 later:
      # dnsProvider = "cloudflare";
      # settings.domains.domain1.prefer_wildcard_cert = true;
      # (and set services.traefik.environmentFiles with CF_DNS_API_TOKEN)

      settings = {
        flags = {
          disable_signup_without_invite = true;
          disable_user_create_org = true;
          enable_acme_cert_sync = false; # stop log spam maybe will be fixed in the future and can be turned on (default) again
        };
      };
    };
  };
}
