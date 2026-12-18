{
  flake.nixosModules.mime = {
    xdg = {
      terminal-exec = {
        enable = true;
        settings = {
          default = ["com.mitchellh.ghostty.desktop"];
        };
      };
      mime.defaultApplications = {
        "text/plain" = "nvim.desktop";
        "text/markdown" = "nvim.desktop";
        "text/x-shellscript" = "nvim.desktop";
        "application/json" = "nvim.desktop";
        "application/toml" = "nvim.desktop";
        "application/yaml" = "nvim.desktop";

        "image/png" = ["qimgv.desktop" "imv.desktop"];
        "image/jpeg" = ["qimgv.desktop" "imv.desktop"];
        "image/gif" = ["qimgv.desktop" "imv.desktop"];
        "image/webp" = ["qimgv.desktop" "imv.desktop"];
        "image/avif" = ["qimgv.desktop" "imv.desktop"];
        "image/svg+xml" = ["qimgv.desktop" "imv.desktop"];

        "video/mp4" = "mpv.desktop";
        "video/x-matroska" = "mpv.desktop";
        "video/webm" = "mpv.desktop";
        "video/quicktime" = "mpv.desktop";
        "video/x-msvideo" = "mpv.desktop";

        "inode/directory" = "org.gnome.Nautilus.desktop";

        "application/pdf" = ["helium.desktop" "org.pwmt.zathura.desktop"];
        "text/html" = "helium.desktop";
        "x-scheme-handler/about" = "helium.desktop";
        "x-scheme-handler/http" = "helium.desktop";
        "x-scheme-handler/https" = "helium.desktop";
        "x-scheme-handler/mailto" = "thunderbird.desktop";
        "x-scheme-handler/unknown" = "helium.desktop";
        "x-scheme-handler/webcal" = "helium.desktop";
        "x-scheme-handler/chrome" = "helium.desktop";
      };
    };
  };
}
