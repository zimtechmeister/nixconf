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
      self.nixosModules.tailscale
      self.nixosModules.pangolin
      self.nixosModules.crowdsec
      self.nixosModules.vps-auto-upgrade
    ];

    nixconf.monitoring = {
      watchedServices = [
        "nixos-upgrade"
        "tailscaled"
        "pangolin"
        "gerbil"
        "traefik"
        "crowdsec"
        "crowdsec-firewall-bouncer"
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

    boot.kernel.sysctl = {
      # SYN flood protection
      "net.ipv4.tcp_syncookies" = 1;
      # Loose reverse-path filtering (safe with WireGuard / Gerbil)
      "net.ipv4.conf.all.rp_filter" = 2;
      "net.ipv4.conf.default.rp_filter" = 2;
      # Ignore ICMP redirects and refuse to send them
      "net.ipv4.conf.all.accept_redirects" = 0;
      "net.ipv4.conf.default.accept_redirects" = 0;
      "net.ipv4.conf.all.secure_redirects" = 0;
      "net.ipv4.conf.default.secure_redirects" = 0;
      "net.ipv4.conf.all.send_redirects" = 0;
      "net.ipv4.conf.default.send_redirects" = 0;
      "net.ipv6.conf.all.accept_redirects" = 0;
      "net.ipv6.conf.default.accept_redirects" = 0;
      # Reject source-routed packets
      "net.ipv4.conf.all.accept_source_route" = 0;
      "net.ipv4.conf.default.accept_source_route" = 0;
      "net.ipv6.conf.all.accept_source_route" = 0;
      "net.ipv6.conf.default.accept_source_route" = 0;
      # Ignore bogus ICMP error responses and broadcast pings
      "net.ipv4.icmp_ignore_bogus_error_responses" = 1;
      "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
    };

    # Disable Tailscale's netfilter rules on the VPS so its ts-input 100.64.0.0/10
    # anti-spoofing drop does not collide with Pangolin/Gerbil's wg0 subnet
    # (100.89.128.0/22). NixOS's nftables firewall already governs inbound traffic.
    services.tailscale.extraSetFlags = [
      "--netfilter-mode=off"
    ];

    # Static IPv4 + IPv6 networking matching Netcup VPS configuration
    networking = {
      hostName = "vps";
      nftables.enable = true;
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

    # Keep Nix & journald lean for 2 GiB RAM / 60 GiB HDD while always keeping 1 rollback generation.
    # Run GC and optimise weekly before the Sunday 04:00 vps-auto-upgrade window to avoid OOM/IO contention.
    programs.nh.clean = {
      enable = true;
      dates = "Sun *-*-* 01:00:00";
      extraArgs = "--keep 2 --keep-since 7d";
    };
    systemd.timers.nh-clean.timerConfig.RandomizedDelaySec = "30min";

    nix = {
      channel.enable = false;
      registry.nixpkgs.flake = inputs.nixpkgs;
      nixPath = ["nixpkgs=flake:nixpkgs"];

      optimise = {
        automatic = true;
        dates = ["Sun *-*-* 02:00:00"];
        randomizedDelaySec = "30min";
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
