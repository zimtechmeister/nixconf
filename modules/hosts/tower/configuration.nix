{
  self,
  inputs,
  ...
}: {
  flake.nixosConfigurations.tower = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      self.nixosModules.hostTower
    ];
  };

  flake.nixosModules.hostTower = {lib, ...}: {
    imports = [
      inputs.disko.nixosModules.disko
      self.diskoConfigurations.tower

      self.nixosModules.workstation
      self.nixosModules.hyprland
      self.nixosModules.eac

      self.nixosModules.gaming
      self.nixosModules.virt-manager
    ];

    hardware.facter.reportPath = ./facter.json;

    networking.hostName = "tower";

    # Keep sshd configured for on-demand use (`sudo systemctl start sshd`) without running at boot
    systemd.services.sshd.wantedBy = lib.mkForce [];

    boot.loader.limine = {
      extraEntries = ''
        /Windows 11
        protocol: efi
        path: fslabel(SYSTEM):/EFI/Microsoft/Boot/bootmgfw.efi
      '';
      secureBoot.autoEnrollKeys.extraArgs = [
        "--microsoft"
        "--firmware-builtin"
      ];
    };
  };
}
