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
        rate_limits = {
          global = {
            window_minutes = 1;
            max_requests = 150;
          };
          auth = {
            window_minutes = 1;
            max_requests = 15;
          };
        };
      };
    };

    services.traefik = {
      staticConfigOptions = {
        # Log JSON access entries to stdout (journald, capped by SystemMaxUse)
        # for CrowdSec ingestion while keeping sensitive headers dropped.
        accessLog = {
          format = "json";
          fields = {
            defaultMode = "keep";
            headers = {
              defaultMode = "drop";
              names = {
                User-Agent = "keep";
              };
            };
          };
        };

        entryPoints.websecure.http = {
          middlewares = [
            "security-headers@file"
            "global-ratelimit@file"
          ];
          tls.options = "default";
        };
      };

      dynamicConfigOptions = {
        http = {
          middlewares = {
            # Safe global headers (avoid blanket frameDeny/CSP so Nextcloud & Pangolin UI don't break)
            security-headers.headers = {
              contentTypeNosniff = true;
              referrerPolicy = "strict-origin-when-cross-origin";
              stsSeconds = 31536000;
              stsIncludeSubdomains = true;
            };

            # Generous entrypoint limit so Harmonia parallel fetches & Nextcloud sync don't hit 429
            global-ratelimit.rateLimit = {
              average = 100;
              burst = 250;
              period = "1s";
            };

            # Stricter rate limit for Pangolin dashboard & API routers
            pangolin-ratelimit.rateLimit = {
              average = 20;
              burst = 40;
              period = "1s";
            };
          };

          routers = {
            api-router.middlewares = ["pangolin-ratelimit@file"];
            next-router.middlewares = ["pangolin-ratelimit@file"];
          };
        };

        tls.options.default = {
          minVersion = "VersionTLS12";
          sniStrict = true;
          cipherSuites = [
            "TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384"
            "TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384"
            "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256"
            "TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256"
            "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256"
            "TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256"
          ];
        };
      };
    };
  };
}
