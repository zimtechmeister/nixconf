{...}: {
  perSystem = {
    pkgs,
    system,
    ...
  }: {
    packages =
      if system == "x86_64-linux"
      then {
        helium = pkgs.callPackage ./_package.nix {};
      }
      else {};
  };
}
