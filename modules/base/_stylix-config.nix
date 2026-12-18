theme: {
  pkgs,
  lib,
  ...
}: {
  stylix = {
    enable = true;

    base16Scheme = theme.colors;
    polarity = "dark";

    image = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/zimtechmeister/wallpaper/refs/heads/master/maelifell-iceland.jpeg";
      hash = "sha256-e6EF1+NsNQ/jtokInzVRPxx9XSjN7zSWQCfeGD0qjg8=";
    };

    imageScalingMode = "tile";

    cursor = {
      package = pkgs.phinger-cursors;
      name = "phinger-cursors-dark";
      size = 24;
    };

    fonts = {
      sizes = {
        terminal = 12;
        applications = 12;
        desktop = 12;
        popups = 12;
      };
      monospace = {
        name = theme.fonts.monospace.name;
        package = lib.getAttrFromPath theme.fonts.monospace.package pkgs;
      };
      sansSerif = {
        name = theme.fonts.sansSerif.name;
        package = lib.getAttrFromPath theme.fonts.sansSerif.package pkgs;
      };
      serif = {
        name = theme.fonts.serif.name;
        package = lib.getAttrFromPath theme.fonts.serif.package pkgs;
      };
      emoji = {
        name = theme.fonts.emoji.name;
        package = lib.getAttrFromPath theme.fonts.emoji.package pkgs;
      };
    };
  };
}
