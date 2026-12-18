{
  flake.nixosModules.smb-client = {
    config,
    pkgs,
    ...
  }: {
    # Expected key in secrets/hosts/<host>.yaml:
    #   smb-password: "<same-samba-password-as-optiplex3000>"
    sops.secrets."smb-password" = {
      owner = "root";
      mode = "0400";
    };

    sops.templates."smb-credentials" = {
      owner = "root";
      mode = "0400";
      content = ''
        username=tim
        password=${config.sops.placeholder."smb-password"}
      '';
    };

    environment.systemPackages = [
      pkgs.cifs-utils
    ];

    # On-demand systemd automount of optiplex3000's SMB share over Tailscale MagicDNS.
    # Auto-unmounts after 60s idle and fails fast if offline so boot/suspend/roaming never hang.
    fileSystems."/mnt/homelab" = {
      device = "//optiplex3000/share";
      fsType = "cifs";
      options = [
        "credentials=${config.sops.templates."smb-credentials".path}"
        "uid=tim"
        "gid=users"
        "file_mode=0664"
        "dir_mode=0775"
        "vers=3.1.1"
        "seal"
        "soft"
        "nofail"
        "_netdev"
        "noauto"
        "x-systemd.automount"
        "x-systemd.idle-timeout=60"
        "x-systemd.device-timeout=5s"
        "x-systemd.mount-timeout=5s"
        "x-systemd.after=network-online.target"
        "x-systemd.after=tailscaled.service"
      ];
    };
  };
}
