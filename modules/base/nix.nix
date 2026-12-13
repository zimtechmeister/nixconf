{
  self,
  inputs,
  ...
}: {
  flake.nixosModules.nix-signing-trust = {
    nix.settings.extra-trusted-public-keys = [
      "tower-1:mXB5w9rt0s2RDKe+tD30pyMkF19K+a13NtSuUbEb4Ac="
      "t480-1:HFCZ89XT1JF72ZN9y59rIqPDW8yKCIAOAVlzMjNsYyA="
    ];
  };

  flake.nixosModules.nix = {
    imports = [
      self.nixosModules.nix-signing-trust
    ];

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
      };
    };
    nixpkgs.config.allowUnfree = true;
  };

  flake.nixosModules.nix-workstation = {config, ...}: {
    imports = [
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
      secret-key-files = [
        config.sops.secrets."nix-signing-key".path
      ];
      extra-substituters = [
        "https://nix-community.cachix.org"
      ];
      extra-trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
  };
}
