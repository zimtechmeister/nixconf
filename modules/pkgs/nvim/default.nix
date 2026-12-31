{inputs, ...}: {
  perSystem = {
    pkgs,
    self',
    lib,
    ...
  }: {
    packages.nvim = pkgs.callPackage ./_wrapper.nix {inherit inputs;};
    apps.nvim = {
      type = "app";
      program = lib.getExe self'.packages.nvim;
      meta.description = "Wrapped Neovim with plugins, LSPs, and Lua configuration";
    };
    devShells.nvim = pkgs.mkShell {
      buildInputs = [self'.packages.nvim];
    };
  };
}
