{
  self,
  inputs,
  ...
}: {
  flake.nixosModules.hyprland = {
    pkgs,
    config,
    ...
  }: {
    imports = [
      self.nixosModules.audio
      self.nixosModules.fonts
      self.nixosModules.home-manager
      self.nixosModules.keyring
      self.nixosModules.localsend
      self.nixosModules.mime
      self.nixosModules.desktop-packages
      self.nixosModules.printing
      self.nixosModules.smb-client
      self.nixosModules.stylix
      inputs.noctalia.nixosModules.default
    ];

    environment.systemPackages = with pkgs; [
      hyprpicker
      hyprscreenshot
      nwg-displays

      self.packages.${pkgs.stdenv.hostPlatform.system}.vicinae
    ];

    nix.settings = {
      extra-substituters = [
        "https://hyprland.cachix.org"
        "https://noctalia.cachix.org"
      ];
      extra-trusted-public-keys = [
        "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };

    programs.hyprland = {
      enable = true;
      withUWSM = false;
      package = self.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
      portalPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
    };

    programs.noctalia = {
      enable = true;
      package = self.packages.${pkgs.stdenv.hostPlatform.system}.noctalia;
      systemd.enable = true;
    };

    # Enable greetd display manager with tuigreet
    services.greetd = {
      enable = true;
      useTextGreeter = true;
      settings = {
        default_session = {
          command = "${pkgs.tuigreet}/bin/tuigreet --time --remember --remember-user-session --asterisks --user-menu --cmd start-hyprland --sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions --xsessions ${config.services.displayManager.sessionData.desktops}/share/xsessions";
          user = "greeter";
        };
      };
    };

    programs.dconf = {
      enable = true;
      profiles.user.databases = [
        {
          settings = {
            "org/gnome/desktop/wm/preferences" = {
              button-layout = ":";
            };
          };
        }
      ];
    };

    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";

      GDK_BACKEND = "wayland,x11,*";
      QT_QPA_PLATFORM = "wayland;xcb";
      SDL_VIDEODRIVER = "wayland,x11";
      CLUTTER_BACKEND = "wayland";
    };
  };
}
