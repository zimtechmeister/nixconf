{
  perSystem = {
    pkgs,
    self',
    lib,
    ...
  }: {
    packages.fish = pkgs.callPackage ./_wrapper.nix {};
    apps.fish = {
      type = "app";
      program = lib.getExe self'.packages.fish;
      meta.description = "Wrapped Fish shell with minimal interactive configuration";
    };
    devShells.fish = pkgs.mkShell {
      buildInputs = [self'.packages.fish];
    };
  };
}
