{
  flake.nixosModules.pangolin = {
    config,
    pkgs,
    ...
  }: {
    sops.secrets = {
      "pangolin-env" = {
        restartUnits = ["pangolin.service"];
      };
      # Expected key in secrets/hosts/vps.yaml:
      #   traefik-env: |
      #     CF_DNS_API_TOKEN=<cloudflare-zone-dns-edit-token>
      "traefik-env" = {
        restartUnits = ["traefik.service"];
      };
    };

    services.pangolin = {
      enable = true;
      package = pkgs.fosrl-pangolin.override {
        edition = "enterprise";
      };
      baseDomain = "zechmeister.top";
      dashboardDomain = "pangolin.zechmeister.top";
      letsEncryptEmail = "tim.zechmeister03@gmail.com";
      dnsProvider = "cloudflare";
      openFirewall = true;
      environmentFile = config.sops.secrets."pangolin-env".path;

      settings = {
        domains.domain1.prefer_wildcard_cert = true;
        server = {
          # MaxMind-compatible MMDBs packaged in nixpkgs (auto-updated with flake.lock,
          # no MaxMind account/license key required) for native country/region/ASN rules.
          maxmind_db_path = "${pkgs.dbip-country-lite}/share/dbip/dbip-country-lite.mmdb";
          maxmind_asn_path = "${pkgs.dbip-asn-lite}/share/dbip/dbip-asn-lite.mmdb";
        };
        flags = {
          disable_signup_without_invite = true;
          disable_user_create_org = true;
          # WORKAROUND(pangolin-acme-cert-sync): Disable ACME cert sync to stop log spam
          # Upstream: https://github.com/NixOS/nixpkgs/pull/609625
          # Added: 2026-12-29
          # Remove when: Upstream nixpkgs services.pangolin fixes ACME cert sync permissions so the default (true) can be restored
          enable_acme_cert_sync = false;
          # Uncomment when enabling Minecraft TCP tunneling:
          # allow_raw_resources = true;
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

    # Uncomment when enabling Minecraft TCP tunneling (also uncomment allow_raw_resources above
    # and entryPoints."tcp-25565" below):
    # networking.firewall.allowedTCPPorts = [25565];

    services.traefik = {
      environmentFiles = [
        config.sops.secrets."traefik-env".path
      ];

      staticConfigOptions = {
        certificatesResolvers.letsencrypt.acme.dnsChallenge = {
          resolvers = [
            "1.1.1.1:53"
            "1.0.0.1:53"
          ];
          propagation.delayBeforeChecks = "10s";
        };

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

        entryPoints = {
          websecure.http = {
            middlewares = [
              "security-headers@file"
              "global-ratelimit@file"
            ];
            tls.options = "default";
          };
          # Uncomment when enabling Minecraft TCP tunneling:
          # tcp-25565.address = ":25565/tcp";
        };
      };

      dynamicConfigOptions = {
        http = {
          middlewares = {
            # Safe global headers (avoid blanket frameDeny/CSP so Immich, Gokapi & Pangolin UI don't break)
            security-headers.headers = {
              contentTypeNosniff = true;
              referrerPolicy = "strict-origin-when-cross-origin";
              stsSeconds = 31536000;
              stsIncludeSubdomains = true;
            };

            # Generous entrypoint limit so Immich photo sync & Gokapi chunked uploads don't hit 429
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
