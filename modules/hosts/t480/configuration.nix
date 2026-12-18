{
  self,
  inputs,
  ...
}: {
  flake.nixosConfigurations.t480 = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostT480
    ];
  };

  flake.nixosModules.hostT480 = {lib, ...}: {
    imports = [
      inputs.disko.nixosModules.disko
      self.diskoConfigurations.t480

      self.nixosModules.workstation
      self.nixosModules.hyprland

      self.nixosModules.bluetooth
      self.nixosModules.kanata
      self.nixosModules.notebook-power

      self.nixosModules.virt-manager
    ];

    hardware.facter.reportPath = ./facter.json;

    networking.hostName = "t480";

    # Keep sshd configured for on-demand use (`sudo systemctl start sshd`) without running at boot
    systemd.services.sshd.wantedBy = lib.mkForce [];

    boot.loader.limine = {
      secureBoot.autoEnrollKeys.extraArgs = [
        "--microsoft"
        "--ignore-immutable"
      ];
    };
  };
}
