{self, ...}: {
  flake.nixosModules.shell = {
    config,
    pkgs,
    lib,
    ...
  }: {
    programs.fish = {
      enable = true;
      package = self.packages.${pkgs.stdenv.hostPlatform.system}.shell;
      shellAliases = lib.mkForce {};
    };
    users.defaultUserShell = config.programs.fish.package;
  };
}
