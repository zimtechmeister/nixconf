{
  flake.nixosModules.gaming = {pkgs, ...}: {
    # NOTE: there is a nixgaming flake https://github.com/fufexan/nix-gaming
    # NOTE: in steam set for specified game launch options
    # gamescope %command%
    # gamemoderun %command%
    # mangohud %command%
    programs = {
      steam = {
        enable = true;
        gamescopeSession.enable = true;
        extraCompatPackages = with pkgs; [
          proton-ge-bin
        ];
      };
      gamemode.enable = true;
    };
    users.users.tim.extraGroups = ["gamemode"];
    environment.systemPackages = with pkgs; [
      mangohud
      prismlauncher
      epic-games-launcher
    ];
  };
}
