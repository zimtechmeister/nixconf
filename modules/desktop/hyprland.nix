{
  self,
  inputs,
  ...
}: {
  flake.nixosModules.hyprland = {
    pkgs,
    lib,
    config,
    options,
    ...
  }: let
    sysPkgs = self.packages.${pkgs.stdenv.hostPlatform.system};
    desktopsDir = config.services.displayManager.sessionData.desktops;
    useNcro = (options.services ? ncro) && config.services.ncro.enable;
  in {
    imports = [
      self.nixosModules.audio
      self.nixosModules.fonts
      self.nixosModules.hjem
      self.nixosModules.keyring
      self.nixosModules.localsend
      self.nixosModules.mime
      self.nixosModules.desktop-packages
      self.nixosModules.printing
      self.nixosModules.smb-client
      self.nixosModules.theme
      inputs.noctalia.nixosModules.default
    ];

    environment.systemPackages = with pkgs; [
      hyprpicker
      hyprscreenshot
      nwg-displays

      sysPkgs.vicinae
    ];

    services.ncro.settings.upstreams = lib.mkIf useNcro [
      {
        url = "https://hyprland.cachix.org";
        priority = 30;
        public_key = "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=";
        on_unavailable = "skip";
      }
      {
        url = "https://noctalia.cachix.org";
        priority = 30;
        public_key = "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4=";
        on_unavailable = "skip";
      }
    ];

    nix.settings = lib.mkIf (!useNcro) {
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
      package = sysPkgs.hyprland;
      portalPackage = sysPkgs.xdg-desktop-portal-hyprland;
    };

    programs.noctalia = {
      enable = true;
      package = sysPkgs.noctalia;
      systemd.enable = true;
    };

    # Enable greetd display manager with tuigreet
    services.greetd = {
      enable = true;
      useTextGreeter = true;
      settings = {
        default_session = {
          command = lib.concatStringsSep " " [
            (lib.getExe pkgs.tuigreet)
            "--time"
            "--remember"
            "--remember-user-session"
            "--asterisks"
            "--user-menu"
            "--cmd start-hyprland"
            "--sessions ${desktopsDir}/share/wayland-sessions"
            "--xsessions ${desktopsDir}/share/xsessions"
          ];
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
      CLUTTER_BACKEND = "wayland";
    };
  };
}
