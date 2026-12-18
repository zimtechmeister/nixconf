{inputs, ...}: {
  flake.nixosModules.secrets = {
    config,
    pkgs,
    ...
  }: {
    imports = [
      inputs.sops-nix.nixosModules.sops
    ];

    sops = {
      defaultSopsFile = ../../secrets/hosts + "/${config.networking.hostName}.yaml";
      defaultSopsFormat = "yaml";

      age = {
        # Automatically use the host's SSH ed25519 private key for decryption
        sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
        # Optional fallback or dedicated age key file:
        # keyFile = "/var/lib/sops-nix/key.txt";
      };

      # Disable automatic lookup of /etc/ssh/ssh_host_rsa_key (we only pre-seed ed25519)
      gnupg.sshKeyPaths = [];

      secrets = {
        "root-password-hash" = {
          neededForUsers = true;
        };
        "tim-password-hash" = {
          neededForUsers = true;
        };
      };
    };

    environment.systemPackages = with pkgs; [
      sops
      age
      ssh-to-age
    ];
  };
}
