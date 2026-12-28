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
  # Generate theme.lua
  themeLua = let
    theme' =
      if theme != null
      then theme
      else {};
    colors = let
      allColors = theme'.colors or {};
      filtered = pkgs.lib.filterAttrs (n: v: (pkgs.lib.hasPrefix "base" n) && !(pkgs.lib.hasInfix "-" n)) allColors;
    in
      pkgs.lib.mapAttrs (n: v: "#${v}") filtered;
    fonts = theme'.fonts or {};
    toLuaTableEntries = attrs: let
      processed =
        pkgs.lib.mapAttrs (n: v:
          if builtins.isAttrs v
          then (v.name or null)
          else v)
        attrs;
      stringAttrs = pkgs.lib.filterAttrs (n: v: builtins.isString v) processed;
    in
      pkgs.lib.concatStringsSep "\n    " (pkgs.lib.mapAttrsToList (name: value: "[${builtins.toJSON name}] = ${builtins.toJSON value},") stringAttrs);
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
  luaConfig = lib.fileset.toSource {
    root = ./lua;
    fileset = lib.fileset.difference ./lua ./lua/.luarc.json;
  };
  # Create a directory for the config files
  configDir = pkgs.symlinkJoin {
    name = "hyprland-config";
    paths = [
      luaConfig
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
    inherit (inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland) version;
    passthru = {
      providedSessions = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland.providedSessions or ["hyprland"];
    };
    paths = [
      inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland
    ];

    nativeBuildInputs = [pkgs.makeWrapper];

    postBuild = ''
      upstream="${inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland}"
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

      # Fix hardcoded paths in desktop files, shell completions, and other integration files
      # Recursively replace directory symlinks under $out (except bin/) with real directories
      # so we can write to the files inside them.
      resolve_dir_symlinks() {
        local dir="$1"
        find "$dir" -mindepth 1 -maxdepth 1 -type l | while read -r sym; do
          if [ -d "$sym" ]; then
            local target
            target=$(readlink -f "$sym")
            rm "$sym"
            mkdir -p "$sym"
            cp -a "$target"/. "$sym/"
            resolve_dir_symlinks "$sym"
          fi
        done
      }

      # Resolve all directory symlinks under $out/share
      if [ -d "$out/share" ]; then
        resolve_dir_symlinks "$out/share"
      fi

      # Find and replace all references to upstream hyprland in text files, pruning bin/ to avoid wrapper loops
      find -L "$out" -path "$out/bin" -prune -o -type f -print | while read -r file; do
        if grep -qI "$upstream" "$file"; then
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
      done
    '';

    meta = {
      mainProgram = "Hyprland";
    };
  }
