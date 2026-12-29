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

  flake.nixosModules.hostTower = {
    imports = [
      inputs.disko.nixosModules.disko
      self.diskoConfigurations.tower

      self.nixosModules.base
      self.nixosModules.hyprland
      self.nixosModules.eac

      self.nixosModules.gaming
      self.nixosModules.virt-manager
    ];

    hardware.facter.reportPath = ./facter.json;

    networking.hostName = "tower";

    # Keep sshd configured for on-demand use (`sudo systemctl start sshd`) without running sshd or fail2ban at boot
    nixconf.ssh.onDemand = true;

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
