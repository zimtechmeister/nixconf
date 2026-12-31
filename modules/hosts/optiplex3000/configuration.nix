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
      watchedServices = [
        "tailscaled"
        "actual"
        "beszel-hub"
        "beszel-agent"
        "gokapi"
        "harmonia"
        "harmonia-deploy"
        "newt"
        "immich-server"
        "immich-machine-learning"
        "karakeep-browser"
        "karakeep-init"
        "karakeep-web"
        "karakeep-workers"
        "madeira-map"
        "meilisearch"
        "ncro"
        "nginx"
        "paperless-web"
        "paperless-consumer"
        "paperless-scheduler"
        "paperless-task-queue"
        "postgresql"
        "redis-immich"
        "redis-paperless"
        "samba-smbd"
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
