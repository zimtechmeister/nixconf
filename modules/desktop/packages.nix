{self, ...}: {
  flake.nixosModules.desktop-packages = {pkgs, ...}: let
    sysPkgs = self.packages.${pkgs.stdenv.hostPlatform.system};
  in {
    environment.systemPackages = with pkgs; [
      wl-kbptr
      wl-clipboard
      cliphist
      wev

      sysPkgs.ghostty

      pulsemixer
      pavucontrol
      easyeffects
      pipewire.jack

      sysPkgs.helium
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
