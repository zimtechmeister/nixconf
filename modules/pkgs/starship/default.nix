{
  perSystem = {pkgs, ...}: {
    packages.starship = pkgs.symlinkJoin {
      name = "starship";
      paths = [pkgs.starship];
      nativeBuildInputs = [pkgs.makeWrapper];
      postBuild = ''
        rm "$out/bin/starship"
        makeWrapper "${pkgs.starship}/bin/starship" "$out/bin/starship" \
          --set-default STARSHIP_CONFIG "${./starship.toml}"
      '';
      meta.mainProgram = "starship";
    };
  };
}
