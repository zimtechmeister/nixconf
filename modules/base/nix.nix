{
  self,
  inputs,
  ...
}: {
  flake.nixosModules.nix-signing-trust = {
    config,
    lib,
    options,
    ...
  }: let
    useHarmoniaClient = config.services.tailscale.enable && !config.services.harmonia.cache.enable;
    useNcro = (options.services ? ncro) && config.services.ncro.enable;
  in
    lib.mkMerge [
      {
        nix.settings.extra-trusted-public-keys = [
          "tower-1:mXB5w9rt0s2RDKe+tD30pyMkF19K+a13NtSuUbEb4Ac="
          "t480-1:HFCZ89XT1JF72ZN9y59rIqPDW8yKCIAOAVlzMjNsYyA="
          "optiplex3000-1:pIayYzgmtF5D4u4Asq5sonF6L+oIt1JU8kF+lYEuU3Q="
        ];
      }
      (lib.mkIf (useHarmoniaClient && !useNcro) {
        nix.settings = {
          connect-timeout = 5;
          fallback = true;
          extra-substituters = [
            "https://harmonia.zechmeister.top"
          ];
        };
      })
    ];

  flake.nixosModules.nix = {
    config,
    lib,
    options,
    ...
  }: let
    useNcro = (options.services ? ncro) && config.services.ncro.enable;
  in {
    imports = [
      self.nixosModules.nix-signing-trust
      inputs.nix-index-database.nixosModules.default
    ];

    sops.secrets."nix-signing-key" = {
      owner = "root";
      mode = "0400";
    };

    programs = {
      nix-index = {
        enable = true;
        enableFishIntegration = true;
      };
      nix-index-database.comma.enable = true;
      tack.enable = true;
      nh = {
        enable = true;
        flake = lib.mkDefault "/home/tim/nixconf";
        # Keep at least 2 generations (current + 1 rollback) and anything from the last 7 days.
        # Run weekly before the Sunday 02:30 flake update so Harmonia keeps closures cached all week.
        clean = {
          enable = true;
          dates = "Sun *-*-* 01:00:00";
          extraArgs = "--keep 2 --keep-since 7d";
        };
      };
    };
    systemd.timers.nh-clean.timerConfig.RandomizedDelaySec = "45min";

    # Pin the system nixpkgs registry and NIX_PATH to this flake's locked nixpkgs without
    # forcing the full unpacked nixpkgs tree into the runtime closure via string interpolation.
    nix = {
      channel.enable = false;
      registry.nixpkgs.flake = inputs.nixpkgs;
      nixPath = ["nixpkgs=flake:nixpkgs"];

      optimise = {
        automatic = true;
        dates = ["Sun *-*-* 03:45:00"];
        randomizedDelaySec = "45min";
        persistent = true;
      };

      settings = {
        trusted-users = ["root"];
        experimental-features = ["nix-command" "flakes"];
        # 128 MiB download buffer (default 1 MiB) avoids libcurl stalls while unpacking large NARs.
        download-buffer-size = 134217728;
        secret-key-files = [
          config.sops.secrets."nix-signing-key".path
        ];
        extra-substituters = lib.mkIf (!useNcro) [
          "https://nix-community.cachix.org"
        ];
        extra-trusted-public-keys = lib.mkIf (!useNcro) [
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        ];
      };
    };
    nixpkgs.config.allowUnfree = true;
  };
}
