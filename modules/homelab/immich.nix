{
  flake.nixosModules.immich = {pkgs, ...}: {
    services.immich = {
      enable = true;
      port = 2283;
      host = "127.0.0.1";
      openFirewall = false;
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
