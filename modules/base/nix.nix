{
  self,
  inputs,
  ...
}: {
  flake.nixosModules.nix-signing-trust = {
    config,
    lib,
    ...
  }: let
    useHarmoniaClient = config.networking.hostName != "optiplex3000";
  in
    lib.mkMerge [
      {
        nix.settings.extra-trusted-public-keys = [
          "tower-1:mXB5w9rt0s2RDKe+tD30pyMkF19K+a13NtSuUbEb4Ac="
          "t480-1:HFCZ89XT1JF72ZN9y59rIqPDW8yKCIAOAVlzMjNsYyA="
          "optiplex3000-1:pIayYzgmtF5D4u4Asq5sonF6L+oIt1JU8kF+lYEuU3Q="
        ];
      }
      (lib.mkIf useHarmoniaClient {
        nix.settings = {
          connect-timeout = 5;
          fallback = true;
          extra-substituters = [
            "https://harmonia.zechmeister.top"
          ];
          netrc-file = config.sops.templates."harmonia-netrc".path;
        };

        sops.secrets."harmonia-password" = {
          sopsFile = ../../secrets/harmonia.yaml;
        };

        sops.templates."harmonia-netrc" = {
          owner = "root";
          group = "wheel";
          mode = "0440";
          content = ''
            machine harmonia.zechmeister.top
            login nix
            password ${config.sops.placeholder."harmonia-password"}
          '';
        };
      })
    ];

  flake.nixosModules.nix = {config, ...}: {
    imports = [
      self.nixosModules.nix-signing-trust
    ];

    sops.secrets."nix-signing-key" = {
      owner = "root";
      mode = "0400";
    };

    # this is for the nixd lsp to get the pkgs from the flake if im correct?
    nix.nixPath = ["nixpkgs=${inputs.nixpkgs}"];

    nix = {
      gc = {
        automatic = true;
        dates = "01:00";
        randomizedDelaySec = "45min";
        persistent = true;
        options = "--delete-older-than 3d";
      };
      optimise = {
        automatic = true;
        dates = ["03:45"];
        randomizedDelaySec = "45min";
        persistent = true;
      };

      settings = {
        trusted-users = ["root"];
        experimental-features = ["nix-command" "flakes"];
        secret-key-files = [
          config.sops.secrets."nix-signing-key".path
        ];
      };
    };
    nixpkgs.config.allowUnfree = true;
  };

  flake.nixosModules.nix-workstation = {
    imports = [
      inputs.nix-index-database.nixosModules.default
    ];

    programs = {
      nix-index = {
        enable = true;
        enableFishIntegration = true;
      };
      nix-index-database.comma.enable = true;
      nh = {
        enable = true;
        # clean = {
        #   enable = true;
        #   extraArgs = "--keep 3 --keep-since 3d";
        #   dates = "hourly";
        # };
      };
    };
    environment.sessionVariables = {
      NH_FLAKE = "/home/tim/nixconf";
    };

    nix.settings = {
      extra-substituters = [
        "https://nix-community.cachix.org"
      ];
      extra-trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
  };
}
