{self, ...}: {
  flake.nixosModules.kde = {pkgs, ...}: {
    imports = [
      self.nixosModules.audio
      self.nixosModules.fonts
      self.nixosModules.localsend
      self.nixosModules.printing
    ];

    # Display manager & KDE Plasma 6 (Wayland via SDDM + KWin)
    services.displayManager.sddm.enable = true;
    services.desktopManager.plasma6.enable = true;

    # Hardware integration (graphics, Bluetooth -> bluedevil, scanners -> skanpage, mDNS printers)
    hardware.graphics = {
      enable = true;
      enable32Bit = true;
    };

    hardware.sane = {
      enable = true;
      extraBackends = [pkgs.sane-airscan];
    };

    services.avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };

    # GUI app store (Discover + Flatpak) and KDE desktop features
    services.flatpak.enable = true;
    programs.kdeconnect.enable = true;
    programs.partition-manager.enable = true;

    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";
    };

    # Everyday desktop applications and KDE utilities not in Plasma 6 defaults
    environment.systemPackages = with pkgs; [
      # KDE utilities
      # kdePackages.dolphin
      kdePackages.kcalc
      kdePackages.filelight
      kdePackages.sddm-kcm
      kdePackages.isoimagewriter

      # Everyday applications
      thunderbird
      libreoffice-qt6-fresh
      hunspell
      hunspellDicts.de_DE
      hunspellDicts.en_US
      vlc

      # Removable media & archive support (Dolphin / Ark)
      ntfs3g
      exfatprogs
      p7zip
      unrar
    ];
  };
}
