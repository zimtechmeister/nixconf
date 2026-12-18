{self, ...}: {
  flake.nixosModules.system = {
    lib,
    pkgs,
    ...
  }: {
    imports = [
      self.nixosModules.secrets
    ];

    # Bootloader
    boot.loader.limine = {
      enable = true;
      package = pkgs.limine-full;
      secureBoot = {
        enable = true;
        sbctl = pkgs.sbctl;
        autoGenerateKeys = true;
        autoEnrollKeys = {
          enable = true;
        };
      };
    };
    environment.systemPackages = with pkgs; [
      sbctl
    ];
    boot.loader.efi.canTouchEfiVariables = true;
    boot.loader.timeout = 5;

    # Networking
    networking.networkmanager.enable = true;
    # Prevent nixos-facter from enabling per-interface dhcpcd alongside NetworkManager
    hardware.facter.detected.dhcp.enable = false;
    # networking.hostName; declared in host-specific configuration

    # Time and Locale
    time.timeZone = "Europe/Berlin";
    i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
    i18n.extraLocaleSettings = {
      LC_ADDRESS = "de_DE.UTF-8";
      LC_IDENTIFICATION = "de_DE.UTF-8";
      LC_MEASUREMENT = "de_DE.UTF-8";
      LC_MONETARY = "de_DE.UTF-8";
      LC_NAME = "de_DE.UTF-8";
      LC_NUMERIC = "de_DE.UTF-8";
      LC_PAPER = "de_DE.UTF-8";
      LC_TELEPHONE = "de_DE.UTF-8";
      LC_TIME = "de_DE.UTF-8";
    };

    # Essential firmware
    hardware.enableAllFirmware = true;

    system.stateVersion = "26.05";
  };
}
