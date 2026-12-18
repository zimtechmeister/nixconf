{
  flake.nixosModules.immich = {pkgs, ...}: {
    # SOPS placeholder:
    # 1. Add secret to secrets.yaml or secrets/hosts/optiplex3000.yaml:
    #    immich-secrets: "DB_PASSWORD=...\n"
    # 2. Uncomment the sops.secrets entry and switch secretsFile below:
    # sops.secrets."immich-secrets" = {
    #   # sopsFile = ../../secrets/hosts/optiplex3000.yaml;
    # };

    services.immich = {
      enable = true;
      port = 2283;
      # host = "immich.zechmeister.top";
      openFirewall = false;
      # secretsFile = config.sops.secrets."immich-secrets".path;
      settings.server.externalDomain = "https://immich.zechmeister.top";
      accelerationDevices = ["/dev/dri/renderD128"];
      environment = {
        LIBVA_DRIVER_NAME = "iHD";
      };
    };

    # Accelerated Video Playback
    hardware.graphics = {
      enable = true;
      extraPackages = with pkgs; [
        intel-media-driver
      ];
    };
    users.users.immich.extraGroups = ["video" "render"];
  };
}
