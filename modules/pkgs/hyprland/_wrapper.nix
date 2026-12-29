{
  lib,
  pkgs,
  inputs,
  theme ? null,
  noctalia,
  vicinae,
  ghostty,
  ...
}: let
  hyprlandPkg = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;

  # Generate theme.lua
  themeLua = let
    theme' =
      if theme != null
      then theme
      else {};
    colors = let
      allColors = theme'.colors or {};
      filtered = lib.filterAttrs (n: _: (lib.hasPrefix "base" n) && !(lib.hasInfix "-" n)) allColors;
    in
      lib.mapAttrs (_: v: "#${v}") filtered;
    fonts = theme'.fonts or {};
    toLuaTableEntries = attrs: let
      processed =
        lib.mapAttrs (_: v:
          if builtins.isAttrs v
          then (v.name or null)
          else v)
        attrs;
      stringAttrs = lib.filterAttrs (_: v: builtins.isString v) processed;
    in
      lib.concatStringsSep "\n    " (lib.mapAttrsToList (name: value: "[${builtins.toJSON name}] = ${builtins.toJSON value},") stringAttrs);
  in
    pkgs.writeText "theme.lua" ''
      return {
        colors = {
          ${toLuaTableEntries colors}
        },
        fonts = {
          ${toLuaTableEntries fonts}
        }
      }
    '';

  nixLua = pkgs.writeText "nix.lua" ''
    return {
      noctalia = "${lib.getExe noctalia}",
      vicinae = "${lib.getExe vicinae}",
      ghostty = "${lib.getExe ghostty}",
      hyprscreenshot = "${lib.getExe pkgs.hyprscreenshot}",
    }
  '';

  # Create a directory for the config files
  configDir = pkgs.symlinkJoin {
    name = "hyprland-config";
    paths = [
      ./lua
      (pkgs.linkFarm "hyprland-theme" [
        {
          name = "theme.lua";
          path = themeLua;
        }
        {
          name = "nix.lua";
          path = nixLua;
        }
      ])
    ];
  };
in
  pkgs.symlinkJoin {
    name = "hyprland";
    inherit (hyprlandPkg) version;
    passthru = {
      providedSessions = hyprlandPkg.providedSessions or ["hyprland"];
    };
    paths = [hyprlandPkg];

    nativeBuildInputs = [pkgs.makeWrapper];

    postBuild = ''
      upstream="${hyprlandPkg}"
      upstream_bin="$upstream/bin/Hyprland"
      if [ ! -e "$upstream_bin" ]; then
        upstream_bin="$upstream/bin/hyprland"
      fi

      rm -f "$out/bin/Hyprland" "$out/bin/hyprland"
      makeWrapper "$upstream_bin" "$out/bin/Hyprland" \
        --set HYPRLAND_CONFIG "${configDir}/hyprland.lua" \
        --prefix PATH : "$out/bin"
      ln -s Hyprland "$out/bin/hyprland"

      if [ -e "$upstream/bin/start-hyprland" ]; then
        rm -f "$out/bin/start-hyprland"
        makeWrapper "$upstream/bin/start-hyprland" "$out/bin/start-hyprland" \
          --set HYPRLAND_CONFIG "${configDir}/hyprland.lua" \
          --prefix PATH : "$out/bin"
      fi

      # Fix hardcoded paths in desktop files, shell completions, and other integration files.
      # Recursively replace directory symlinks under $out/share with real directories
      # so we can rewrite files inside them safely.
      resolve_dir_symlinks() {
        local dir="$1"
        while IFS= read -r -d "" sym; do
          if [ -d "$sym" ]; then
            local target
            target=$(readlink -f "$sym")
            rm "$sym"
            mkdir -p "$sym"
            cp -a "$target"/. "$sym/"
            resolve_dir_symlinks "$sym"
          fi
        done < <(find "$dir" -mindepth 1 -maxdepth 1 -type l -print0)
      }

      if [ -d "$out/share" ]; then
        resolve_dir_symlinks "$out/share"

        while IFS= read -r -d "" file; do
          if grep -qIF "$upstream" "$file"; then
            if [ -L "$file" ]; then
              target=$(readlink -f "$file")
              rm "$file"
              cp "$target" "$file"
            fi
            chmod +w "$file"
            substituteInPlace "$file" \
              --replace-quiet "$upstream/bin/hyprland" "$out/bin/hyprland" \
              --replace-quiet "$upstream/bin/Hyprland" "$out/bin/Hyprland" \
              --replace-quiet "$upstream/bin/start-hyprland" "$out/bin/start-hyprland" \
              --replace-quiet "$upstream/bin/" "$out/bin/"
          fi
        done < <(find -L "$out/share" -type f -print0)
      fi
    '';

    meta = {
      mainProgram = "Hyprland";
    };
  }
