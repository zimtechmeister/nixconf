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

    # Sound (PipeWire)
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      wireplumber.enable = true;
    };

    services.gvfs.enable = true;

    security.rtkit.enable = true;

    # Printing / CUPS
    services.printing.enable = true;
  };
}
