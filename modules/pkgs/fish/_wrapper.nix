{
  lib,
  makeWrapper,
  symlinkJoin,
  writeTextDir,
  fish,
  extraPackages ? [],
  interactiveShellInit ? "",
  shellAliases ? {},
}: let
  # Generate the alias fish script from the shellAliases attrset
  aliasLines = lib.mapAttrsToList (name: value: "alias ${name} ${lib.escapeShellArg value}") shellAliases;
  aliasConfig = lib.concatStringsSep "\n" aliasLines;

  # Install the interactive config directly into share/fish/vendor_conf.d via symlinkJoin
  # so it never tries to write into a read-only symlinked share/fish directory.
  interactiveConfig = writeTextDir "share/fish/vendor_conf.d/interactive.fish" ''
    if status is-interactive
      # Disable fish greeting
      set -g fish_greeting

      # Use vi key bindings
      fish_vi_key_bindings

      # Default minimal Shell Aliases
      alias grep 'grep -i --color=auto'
      alias mv 'mv -i'
      alias cp 'cp -i'

      # Custom aliases
      ${aliasConfig}

      # Custom interactive shell init
      ${interactiveShellInit}
    end
  '';
in
  symlinkJoin {
    name = "fish";
    paths = [fish interactiveConfig] ++ extraPackages;

    nativeBuildInputs = [makeWrapper];

    postBuild = ''
      # Remove the un-wrapped symlink to fish
      rm "$out/bin/fish"

      # Create our wrapped fish binary with PATH and XDG_DATA_DIRS for extraPackages and vendor_conf.d
      makeWrapper "${fish}/bin/fish" "$out/bin/fish" \
        --prefix PATH : "$out/bin" \
        --prefix XDG_DATA_DIRS : "$out/share"
    '';

    passthru = {
      shellPath = "/bin/fish";
    };

    meta = {
      mainProgram = "fish";
    };
  }
