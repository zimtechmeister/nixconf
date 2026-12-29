{
  flake.nixosModules.smb = {
    config,
    pkgs,
    ...
  }: let
    smbUser = "tim";
  in {
    # Expected key in secrets/hosts/<host>.yaml:
    #   smb-password: "<strong-samba-password>"
    sops.secrets."smb-password" = {
      owner = "root";
      mode = "0400";
      restartUnits = ["samba-smbd.service"];
    };

    services.samba = {
      enable = true;
      openFirewall = true;
      winbindd.enable = false;

      settings = {
        global = {
          workgroup = "WORKGROUP";
          "server string" = config.networking.hostName;
          "netbios name" = config.networking.hostName;
          security = "user";
          "hosts allow" = "100.64.0.0/10 192.168.0.0/16 10.0.0.0/8 172.16.0.0/12 127.0.0.1 localhost";
          "hosts deny" = "0.0.0.0/0";
          "server min protocol" = "SMB3";
          # Keep session-level encryption optional ("if_required") so anonymous IPC$ share
          # enumeration in Dolphin/Nautilus doesn't abort before prompting for credentials.
          "smb encrypt" = "if_required";
          "load printers" = "no";
          printing = "bsd";
          "printcap name" = "/dev/null";
          "disable spoolss" = "yes";
        };

        share = {
          path = "/srv/smb/share";
          browseable = "yes";
          "read only" = "no";
          "guest ok" = "no";
          "valid users" = smbUser;
          "force user" = smbUser;
          "force group" = "users";
          "create mask" = "0664";
          "directory mask" = "0775";
          "smb encrypt" = "desired";
        };
      };
    };

    # Keep Samba's password DB in sync with SOPS so no manual `smbpasswd` step is needed.
    systemd.services.samba-smbd.preStart = ''
      set -euo pipefail
      pw="$(${pkgs.coreutils}/bin/tr -d '\r\n' < "${config.sops.secrets."smb-password".path}")"
      if [ -z "$pw" ]; then
        echo "ERROR: smb-password secret is empty" >&2
        exit 1
      fi
      printf '%s\n%s\n' "$pw" "$pw" | ${config.services.samba.package}/bin/smbpasswd -s -a ${smbUser}
    '';

    services.samba-wsdd = {
      enable = true;
      openFirewall = true;
    };

    # Advertise SMB share via mDNS so Nautilus/Dolphin discover optiplex3000 automatically on LAN.
    services.avahi = {
      enable = true;
      openFirewall = true;
      settings.publish = {
        disable-publishing = false;
        disable-user-service-publishing = false;
        publish-addresses = true;
      };
      extraServiceFiles.smb = ''
        <?xml version="1.0" standalone='no'?>
        <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
        <service-group>
          <name replace-wildcards="yes">%h</name>
          <service>
            <type>_smb._tcp</type>
            <port>445</port>
          </service>
        </service-group>
      '';
    };

    systemd.tmpfiles.rules = [
      "d /srv/smb 0755 root root -"
      "d /srv/smb/share 0775 ${smbUser} users -"
    ];
  };
}
