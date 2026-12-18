{self, ...}: {
  flake.nixosModules.desktop-packages = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      wl-kbptr
      wl-clipboard
      cliphist
      wev

      texliveMedium

      self.packages.${pkgs.stdenv.hostPlatform.system}.ghostty

      pulsemixer
      pavucontrol
      easyeffects
      pipewire.jack

      self.packages.${pkgs.stdenv.hostPlatform.system}.helium
      firefox

      discord
      thunderbird

      nautilus
      kdePackages.dolphin
      kdePackages.kio-extras
      adwaita-icon-theme
      adwaita-icon-theme-legacy
      go-mtpfs
      zathura
      mpv
      vlc
      imv
      qimgv

      # useful tools
      switcheroo
      pandoc
      imagemagick
    ];

    services.gvfs.enable = true;
  };
}
