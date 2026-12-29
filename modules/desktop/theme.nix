{self, ...}: {
  flake.nixosModules.theme = {
    pkgs,
    lib,
    ...
  }: let
    inherit (self.themeNoHash) colors fonts cursor;

    c = name: "#${colors.${name}}";
    argb = alpha: name: "#${alpha}${colors.${name}}";
    hexToRgb = hex: let
      r = toString (lib.fromHexString (builtins.substring 0 2 hex));
      g = toString (lib.fromHexString (builtins.substring 2 2 hex));
      b = toString (lib.fromHexString (builtins.substring 4 2 hex));
    in "${r},${g},${b}";
    rgb = name: hexToRgb colors.${name};

    fontSize = 12;
    gtkTheme = "adw-gtk3-dark";
    iconTheme = "Adwaita";
    sansFont = "${fonts.sansSerif.name} ${toString fontSize}";
    qtFont = name: "${name},${toString fontSize},-1,5,400,0,0,0,0,0,0,0,0,0,0,1";

    gtkCss = ''
      @define-color accent_color ${c "base16"};
      @define-color accent_bg_color ${c "base0D"};
      @define-color accent_fg_color ${c "base06"};

      @define-color destructive_color ${c "base12"};
      @define-color destructive_bg_color ${c "base08"};
      @define-color destructive_fg_color ${c "base06"};

      @define-color success_color ${c "base14"};
      @define-color success_bg_color ${c "base0B"};
      @define-color success_fg_color ${c "base00"};

      @define-color warning_color ${c "base13"};
      @define-color warning_bg_color ${c "base0A"};
      @define-color warning_fg_color ${c "base00"};

      @define-color error_color ${c "base12"};
      @define-color error_bg_color ${c "base08"};
      @define-color error_fg_color ${c "base06"};

      @define-color window_bg_color ${c "base00"};
      @define-color window_fg_color ${c "base05"};

      @define-color view_bg_color ${c "base00"};
      @define-color view_fg_color ${c "base05"};

      @define-color headerbar_bg_color ${c "base01"};
      @define-color headerbar_fg_color ${c "base05"};
      @define-color headerbar_border_color ${c "base02"};
      @define-color headerbar_backdrop_color ${c "base00"};
      @define-color headerbar_shade_color rgba(0, 0, 0, 0.36);

      @define-color card_bg_color ${c "base01"};
      @define-color card_fg_color ${c "base05"};
      @define-color card_shade_color rgba(0, 0, 0, 0.36);

      @define-color dialog_bg_color ${c "base01"};
      @define-color dialog_fg_color ${c "base05"};

      @define-color popover_bg_color ${c "base01"};
      @define-color popover_fg_color ${c "base05"};
      @define-color popover_shade_color rgba(0, 0, 0, 0.36);

      @define-color sidebar_bg_color ${c "base01"};
      @define-color sidebar_fg_color ${c "base05"};
      @define-color sidebar_backdrop_color ${c "base00"};
      @define-color sidebar_shade_color rgba(0, 0, 0, 0.25);

      @define-color secondary_sidebar_bg_color ${c "base01"};
      @define-color secondary_sidebar_fg_color ${c "base05"};
      @define-color secondary_sidebar_backdrop_color ${c "base00"};
      @define-color secondary_sidebar_shade_color rgba(0, 0, 0, 0.25);

      @define-color thumbnail_bg_color ${c "base01"};
      @define-color thumbnail_fg_color ${c "base05"};

      @define-color shade_color rgba(0, 0, 0, 0.36);
      @define-color scrollbar_outline_color rgba(0, 0, 0, 0.5);
    '';

    gtkSettingsIni = ''
      [Settings]
      gtk-application-prefer-dark-theme=true
      gtk-theme-name=${gtkTheme}
      gtk-icon-theme-name=${iconTheme}
      gtk-cursor-theme-name=${cursor.name}
      gtk-cursor-theme-size=${toString cursor.size}
      gtk-font-name=${sansFont}
    '';

    # QPalette::ColorRole order (0..20) for qt5ct / qt6ct
    mkPalette = {
      windowText ? "base05",
      text ? "base05",
      buttonText ? "base05",
      highlight ? "base0D",
      highlightedText ? "base06",
    }:
      lib.concatStringsSep ", " [
        (argb "ff" windowText) # WindowText
        (argb "ff" "base01") # Button
        (argb "ff" "base03") # Light
        (argb "ff" "base02") # Midlight
        (argb "ff" "base11") # Dark
        (argb "ff" "base02") # Mid
        (argb "ff" text) # Text
        (argb "ff" "base06") # BrightText
        (argb "ff" buttonText) # ButtonText
        (argb "ff" "base00") # Base
        (argb "ff" "base00") # Window
        (argb "ff" "base11") # Shadow
        (argb "ff" highlight) # Highlight
        (argb "ff" highlightedText) # HighlightedText
        (argb "ff" "base16") # Link
        (argb "ff" "base17") # LinkVisited
        (argb "ff" "base01") # AlternateBase
        (argb "ff" "base00") # NoRole
        (argb "ff" "base01") # ToolTipBase
        (argb "ff" "base05") # ToolTipText
        (argb "80" "base04") # PlaceholderText
      ];

    qtColorScheme = pkgs.writeText "nix-qt.conf" ''
      [ColorScheme]
      active_colors=${mkPalette {}}
      disabled_colors=${mkPalette {
        windowText = "base04";
        text = "base04";
        buttonText = "base04";
        highlight = "base02";
        highlightedText = "base04";
      }}
      inactive_colors=${mkPalette {
        highlight = "base02";
        highlightedText = "base05";
      }}
    '';

    qtctConf = ''
      [Appearance]
      color_scheme_path=${qtColorScheme}
      custom_palette=true
      icon_theme=breeze-dark
      standard_dialogs=default
      style=Breeze

      [Fonts]
      fixed="${qtFont fonts.monospace.name}"
      general="${qtFont fonts.sansSerif.name}"
    '';

    mkKdeColorSection = section: {
      bgAlt,
      bgNormal,
      decFocus ? "base0D",
      fgActive ? "base16",
      fgInactive ? "base04",
      fgLink ? "base16",
      fgNormal ? "base05",
    }: ''
      [Colors:${section}]
      BackgroundAlternate=${rgb bgAlt}
      BackgroundNormal=${rgb bgNormal}
      DecorationFocus=${rgb decFocus}
      DecorationHover=${rgb "base16"}
      ForegroundActive=${rgb fgActive}
      ForegroundInactive=${rgb fgInactive}
      ForegroundLink=${rgb fgLink}
      ForegroundNegative=${rgb "base12"}
      ForegroundNeutral=${rgb "base13"}
      ForegroundNormal=${rgb fgNormal}
      ForegroundPositive=${rgb "base14"}
      ForegroundVisited=${rgb "base17"}
    '';

    # KDE Frameworks apps (e.g. Dolphin) read KColorScheme colors from kdeglobals
    kdeglobals = ''
      [General]
      ColorScheme=NixTheme
      Name=NixTheme
      fixed=${qtFont fonts.monospace.name}
      font=${qtFont fonts.sansSerif.name}

      [Icons]
      Theme=breeze-dark

      [KDE]
      widgetStyle=Breeze

      ${mkKdeColorSection "Window" {
        bgAlt = "base01";
        bgNormal = "base00";
      }}
      ${mkKdeColorSection "View" {
        bgAlt = "base01";
        bgNormal = "base00";
      }}
      ${mkKdeColorSection "Button" {
        bgAlt = "base02";
        bgNormal = "base01";
      }}
      ${mkKdeColorSection "Selection" {
        bgAlt = "base0D";
        bgNormal = "base0D";
        decFocus = "base16";
        fgActive = "base06";
        fgInactive = "base05";
        fgLink = "base06";
        fgNormal = "base06";
      }}
      ${mkKdeColorSection "Tooltip" {
        bgAlt = "base02";
        bgNormal = "base01";
      }}
      ${mkKdeColorSection "Header" {
        bgAlt = "base00";
        bgNormal = "base01";
      }}
      ${mkKdeColorSection "Complementary" {
        bgAlt = "base01";
        bgNormal = "base00";
      }}
      [WM]
      activeBackground=${rgb "base01"}
      activeBlend=${rgb "base05"}
      activeForeground=${rgb "base05"}
      inactiveBackground=${rgb "base00"}
      inactiveBlend=${rgb "base04"}
      inactiveForeground=${rgb "base04"}
    '';

    cursorIndexTheme = ''
      [Icon Theme]
      Name=Default
      Comment=Default Cursor Theme
      Inherits=${cursor.name}
    '';
  in {
    environment.systemPackages = [
      (lib.getAttrFromPath cursor.package pkgs)
      pkgs.adw-gtk3
      pkgs.kdePackages.breeze-icons
    ];

    environment.sessionVariables = {
      XCURSOR_THEME = cursor.name;
      XCURSOR_SIZE = toString cursor.size;
      HYPRCURSOR_THEME = cursor.name;
      HYPRCURSOR_SIZE = toString cursor.size;
    };

    qt = {
      enable = true;
      platformTheme = "qt5ct";
      style = "breeze";
    };

    console.colors = [
      colors.base00
      colors.base08
      colors.base0B
      colors.base0A
      colors.base0D
      colors.base0E
      colors.base0C
      colors.base05
      colors.base03
      colors.base12
      colors.base14
      colors.base13
      colors.base16
      colors.base17
      colors.base15
      colors.base07
    ];

    programs.dconf = {
      enable = true;
      profiles.user.databases = [
        {
          settings."org/gnome/desktop/interface" = {
            color-scheme = "prefer-dark";
            gtk-theme = gtkTheme;
            icon-theme = iconTheme;
            cursor-theme = cursor.name;
            cursor-size = lib.gvariant.mkInt32 cursor.size;
            font-name = sansFont;
            document-font-name = "${fonts.serif.name} ${toString fontSize}";
            monospace-font-name = "${fonts.monospace.name} ${toString fontSize}";
          };
        }
      ];
    };

    hjem.users.tim = {
      xdg.config.files = {
        "gtk-3.0/gtk.css".text = gtkCss;
        "gtk-3.0/settings.ini".text = gtkSettingsIni;
        "gtk-4.0/gtk.css".text = gtkCss;
        "gtk-4.0/settings.ini".text = gtkSettingsIni;
        "qt5ct/qt5ct.conf".text = qtctConf;
        "qt5ct/colors/nix.conf".source = qtColorScheme;
        "qt6ct/qt6ct.conf".text = qtctConf;
        "qt6ct/colors/nix.conf".source = qtColorScheme;
        "kdeglobals".text = kdeglobals;
      };

      xdg.data.files = {
        "icons/default/index.theme".text = cursorIndexTheme;
      };
    };
  };
}
