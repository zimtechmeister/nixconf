{
  self,
  inputs,
  ...
}: {
  flake.nixosConfigurations.vps = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostVps
    ];
  };

  flake.nixosModules.hostVps = {
    lib,
    modulesPath,
    pkgs,
    ...
  }: {
    imports = [
      (modulesPath + "/profiles/qemu-guest.nix")
      inputs.disko.nixosModules.disko
      self.diskoConfigurations.vps

      self.nixosModules.nix-signing-trust
      self.nixosModules.secrets
      self.nixosModules.ssh
      self.nixosModules.users
      self.nixosModules.zram
      self.nixosModules.monitoring
      self.nixosModules.pangolin
      self.nixosModules.vps-auto-upgrade
    ];

    nixconf.monitoring = {
      diskUsageThreshold = 85;
      watchedServices = [
        "nixos-upgrade"
        "pangolin"
        "gerbil"
        "traefik"
      ];
    };

    nixpkgs.hostPlatform = "x86_64-linux";
    nixpkgs.config.allowUnfree = true;

    # Hybrid BIOS + UEFI GRUB so the VPS boots on Netcup's default BIOS
    # and continues booting if UEFI is ever toggled on in the Netcup SCP.
    boot.loader.efi = {
      canTouchEfiVariables = false;
      efiSysMountPoint = "/boot";
    };
    boot.loader.grub = {
      enable = true;
      device = "/dev/vda";
      efiSupport = true;
      efiInstallAsRemovable = true;
    };

    # Static IPv4 + IPv6 networking matching Netcup VPS configuration
    networking = {
      hostName = "vps";
      useNetworkd = true;
      useDHCP = false;
      nameservers = [
        "46.38.252.230"
        "46.38.225.230"
        "2a03:4000:0:1::e1e6"
        "1.1.1.1"
      ];
    };

    systemd.network = {
      enable = true;
      networks."10-wan" = {
        matchConfig.MACAddress = "d6:f4:b5:7a:12:bf";
        address = [
          "62.83.181.20/22"
          "2a03:4000:26:1185:d4f4:b5ff:fe7a:12bf/64"
        ];
        routes = [
          {
            Gateway = "62.83.180.1";
            GatewayOnLink = true;
          }
          {
            Gateway = "fe80::1";
            GatewayOnLink = true;
          }
        ];
        networkConfig = {
          DHCP = "no";
          IPv6AcceptRA = false;
        };
      };
    };

    # No NetworkManager on the VPS
    users.users.tim.extraGroups = lib.mkForce ["wheel"];

    # Keep Nix & journald lean for 2 GiB RAM / 60 GiB HDD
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

    services.journald.settings.Journal = {
      SystemMaxUse = "200M";
    };

    environment.systemPackages = with pkgs; [
      vim
      htop
      curl
      jq
      git
      ripgrep
      wireguard-tools
    ];

    time.timeZone = "Europe/Berlin";
    i18n.defaultLocale = "en_US.UTF-8";
    system.stateVersion = "26.05";
  };
}
