{
  perSystem = {
    pkgs,
    lib,
    self',
    ...
  }: let
    updateScript = pkgs.writeShellApplication {
      name = "update";
      runtimeInputs = with pkgs; [
        git
        nix
        nix-update
        tack
      ];
      text = ''
        repo_root=$(git rev-parse --show-toplevel)
        cd "$repo_root"
        tack update
        nix-update --flake helium
      '';
    };
  in {
    packages.update = updateScript;
    apps.update = {
      type = "app";
      program = lib.getExe self'.packages.update;
      meta.description = "Update tack pins and pinned packages";
    };
  };
}
