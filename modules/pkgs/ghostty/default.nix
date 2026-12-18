{
  perSystem = {
    pkgs,
    theme,
    ...
  }: let
    nixTheme = pkgs.writeTextDir "share/ghostty/themes/nixTheme" ''
      palette = 0=#${theme.colors.base00}
      palette = 1=#${theme.colors.base08}
      palette = 2=#${theme.colors.base0B}
      palette = 3=#${theme.colors.base0A}
      palette = 4=#${theme.colors.base0D}
      palette = 5=#${theme.colors.base0E}
      palette = 6=#${theme.colors.base0C}
      palette = 7=#${theme.colors.base03}
      palette = 8=#${theme.colors.base04}
      palette = 9=#${theme.colors.base12}
      palette = 10=#${theme.colors.base14}
      palette = 11=#${theme.colors.base13}
      palette = 12=#${theme.colors.base16}
      palette = 13=#${theme.colors.base17}
      palette = 14=#${theme.colors.base15}
      palette = 15=#${theme.colors.base05}
      background = #${theme.colors.base00}
      foreground = #${theme.colors.base05}
      cursor-color = #${theme.colors.base05}
      cursor-text = #${theme.colors.base00}
      selection-background = #${theme.colors.base03}
      selection-foreground = #${theme.colors.base05}
    '';
    ghosttyConfig = pkgs.replaceVars ./config {
      monospaceFont = theme.fonts.monospace.name;
    };
  in {
    packages.ghostty = pkgs.symlinkJoin {
      name = "ghostty";
      paths = [
        pkgs.ghostty
        nixTheme
      ];
      postBuild = ''
        # Replace bin/ghostty with a wrapper that only injects --config-file when
        # launching the terminal/daemon, keeping CLI +actions (e.g. +ssh, +list-themes)
        # and --help/--version working.
        rm -f "$out/bin/ghostty" "$out/bin/.ghostty-wrapped"
        cat > "$out/bin/ghostty" <<EOF
        #!${pkgs.runtimeShell}
        export GHOSTTY_RESOURCES_DIR="$out/share/ghostty"
        export PATH="$out/bin\''${PATH:+:\$PATH}"
        case "\''${1:-}" in
          +*|-h|--help|--version)
            exec -a "\$0" "${pkgs.ghostty}/bin/ghostty" "\$@"
            ;;
          *)
            exec -a "\$0" "${pkgs.ghostty}/bin/ghostty" --config-file="${ghosttyConfig}" "\$@"
            ;;
        esac
        EOF
        chmod +x "$out/bin/ghostty"

        # Rewrite hardcoded upstream bin references in systemd, dbus, and desktop files
        upstream="${pkgs.ghostty}"
        for rel in \
          "share/systemd/user/app-com.mitchellh.ghostty.service" \
          "share/dbus-1/services/com.mitchellh.ghostty.service" \
          "share/applications/com.mitchellh.ghostty.desktop"
        do
          if [ -e "$out/$rel" ]; then
            cur="$out"
            IFS='/' read -ra parts <<< "$(dirname "$rel")"
            for part in "''${parts[@]}"; do
              cur="$cur/$part"
              if [ -L "$cur" ]; then
                target=$(readlink -f "$cur")
                rm "$cur"
                mkdir -p "$cur"
                cp -a "$target"/. "$cur/"
              fi
            done
            if [ -L "$out/$rel" ]; then
              target=$(readlink -f "$out/$rel")
              rm "$out/$rel"
              cp "$target" "$out/$rel"
            fi
            chmod +w "$out/$rel"
            substituteInPlace "$out/$rel" \
              --replace-quiet "$upstream/bin/ghostty" "$out/bin/ghostty"
          fi
        done
      '';
      meta.mainProgram = "ghostty";
    };
  };
}
