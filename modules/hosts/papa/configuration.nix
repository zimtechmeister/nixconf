{
  self,
  inputs,
  ...
}: {
  flake.nixosConfigurations.papa = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostPapa
    ];
  };

  flake.nixosModules.hostPapa = {
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [
      # Hardware configuration (add one once generated on the target machine):
      # - Prefix manual hardware-configuration.nix with '_' so import-tree ignores it:
      #   ./_hardware-configuration.nix
      # - Or generate facter.json (`sudo nix run nixpkgs#nixos-facter -- -o facter.json`)
      #   and uncomment `hardware.facter.reportPath = ./facter.json;` below.

      self.nixosModules.base
      self.nixosModules.kde
    ];

    # hardware.facter.reportPath = ./facter.json;
    nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

    networking.hostName = "papa";

    # German system language and keyboard layout
    i18n.defaultLocale = "de_DE.UTF-8";
    console.keyMap = "de";
    services.xserver.xkb = {
      layout = "de";
      variant = "";
    };

    sops.secrets."wolfgang-password-hash" = {
      neededForUsers = true;
    };

    users.users."wolfgang" = {
      isNormalUser = true;
      description = "Wolfgang";
      extraGroups = [
        "networkmanager"
        "wheel"
        "scanner"
        "lp"
      ];
      shell = pkgs.bashInteractive;
      hashedPasswordFile = config.sops.secrets."wolfgang-password-hash".path;
    };
  };
}
