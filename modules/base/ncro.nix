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

        upstreams = lib.mkBefore (
          lib.optional useHarmoniaClient {
            url = "https://harmonia.zechmeister.top";
            priority = 5;
            public_key = "optiplex3000-1:pIayYzgmtF5D4u4Asq5sonF6L+oIt1JU8kF+lYEuU3Q=";
            on_unavailable = "skip";
          }
          ++ [
            {
              url = "https://cache.nixos.org";
              priority = 10;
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
