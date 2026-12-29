{
  perSystem = {
    pkgs,
    self',
    ...
  }: let
    # Pre-generate static Fish init scripts at build time so launching an interactive
    # shell avoids 4 synchronous subprocess forks on every startup.
    mkFishInit = name: pkg: cmd:
      pkgs.runCommand "${name}-init.fish" {
        nativeBuildInputs = [pkg];
      } ''
        export HOME="$TMPDIR"
        ${cmd} > "$out"
      '';

    carapaceInit = mkFishInit "carapace" pkgs.carapace "CARAPACE_BRIDGES='zsh,fish,bash,inshellisense' carapace _carapace fish";
    zoxideInit = mkFishInit "zoxide" pkgs.zoxide "zoxide init fish";
    atuinInit = mkFishInit "atuin" pkgs.atuin "atuin init fish";
    starshipInit = mkFishInit "starship" self'.packages.starship "starship init fish --print-full-init";
  in {
    packages.shell = let
      # Override the minimal fish package with our customized interactive configurations and packages
      customFish = self'.packages.fish.override {
        extraPackages = with pkgs; [
          lsd
          lazygit
          carapace
          self'.packages.starship
          zoxide
          superfile
          atuin
          fishPlugins.bass
        ];
        shellAliases = {
          ls = "lsd -lhAg --group-dirs first --header";
          lg = "lazygit";
        };
        interactiveShellInit = ''
          # Carapace completions
          set -gx CARAPACE_BRIDGES 'zsh,fish,bash,inshellisense'
          source ${carapaceInit}

          # Zoxide cd replacement
          source ${zoxideInit}

          # Atuin shell history
          source ${atuinInit}

          # Starship prompt
          source ${starshipInit}
        '';
      };
    in
      pkgs.symlinkJoin {
        name = "shell";
        paths = [
          customFish
          # In the future, we can add other wrapped shells (like customZsh, customNushell) here!
        ];

        passthru = {
          shellPath = "/bin/fish";
        };

        meta = {
          mainProgram = "fish";
        };
      };
  };
}
