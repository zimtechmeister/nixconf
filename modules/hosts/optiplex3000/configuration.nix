{
  self,
  inputs,
  ...
}: {
  flake.nixosConfigurations.optiplex3000 = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostOptiplex3000
    ];
  };

  flake.nixosModules.hostOptiplex3000 = {
    imports = [
      inputs.disko.nixosModules.disko
      self.diskoConfigurations.optiplex3000

      self.nixosModules.base
      self.nixosModules.homelab
      self.nixosModules.monitoring
    ];

    hardware.facter.reportPath = ./facter.json;

    networking.hostName = "optiplex3000";

    nixconf.monitoring = {
      smartd = true;
      diskUsageThreshold = 85;
      watchedServices = [
        "beszel-hub"
        "beszel-agent"
        "harmonia"
        "harmonia-flake-update"
        "newt"
        "immich-server"
        "immich-machine-learning"
        "nginx"
        "phpfpm-nextcloud"
        "nextcloud-cron"
        "postgresql"
        "redis-immich"
        "redis-nextcloud"
        "smartd"
      ];
    };

    boot.loader.limine = {
      secureBoot.autoEnrollKeys.extraArgs = [
        "--microsoft"
        "--firmware-builtin"
      ];
    };
  };
}
