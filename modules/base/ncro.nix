{inputs, ...}: {
  flake.nixosModules.ncro = {
    config,
    lib,
    ...
  }: let
    cfg = config.services.ncro;
    useHarmoniaClient = config.services.tailscale.enable && !config.services.harmonia.cache.enable;
  in {
    imports = [
      inputs.ncro.nixosModules.default
    ];

    services.ncro = {
      enable = lib.mkDefault true;
      settings = {
        logging.timestamps = false;

        # Match Nix's default http-connections (25) instead of ncro's default 8 so mass
        # .narinfo queries aren't throttled per upstream.
        cache.mass_query.per_upstream_max_inflight = 24;

        upstreams = lib.mkBefore (
          # Same priority as cache.nixos.org so ncro races both in parallel:
          # on LAN Harmonia wins (~1-3ms), while away over WAN cache.nixos.org wins.
          lib.optional useHarmoniaClient {
            url = "https://harmonia.zechmeister.top";
            priority = 10;
            public_key = "optiplex3000-1:pIayYzgmtF5D4u4Asq5sonF6L+oIt1JU8kF+lYEuU3Q=";
            on_unavailable = "skip";
          }
          ++ [
            {
              url = "https://cache.nixos.org";
              priority = 10;
              # Let Nix fetch large NARs directly from Fastly over HTTP/2 instead of
              # proxying bodies through ncro's HTTP/1.1 client.
              nar_url_mode = "to_upstream";
              public_key = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
            }
            {
              url = "https://nix-community.cachix.org";
              priority = 20;
              public_key = "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=";
              on_unavailable = "skip";
            }
          ]
        );

        fallback_cache = {
          enabled = true;
          url = "https://cache.nixos.org";
          public_key = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
        };
      };
    };

    environment.systemPackages = lib.mkIf cfg.enable [cfg.package];

    # Point Nix exclusively at ncro so it can race and route across all configured upstreams.
    # Zero positive narinfo TTL prevents Nix from pinning a stale compressed URL extension
    # across mixed upstreams (uncompressed Harmonia, xz cache.nixos.org, zstd cachix).
    nix.settings = lib.mkIf cfg.enable {
      substituters = lib.mkForce ["http://localhost:${toString cfg.port}"];
      narinfo-cache-positive-ttl = 0;
      connect-timeout = lib.mkDefault 5;
      fallback = lib.mkDefault true;
    };
  };
}
