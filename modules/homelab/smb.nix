{
  flake.nixosModules.smb = {config, ...}: {
    # One-time setup after deploying: set the Samba password for `tim`:
    #   sudo smbpasswd -a tim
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
          "guest account" = "nobody";
          "map to guest" = "bad user";
          "server min protocol" = "SMB3";
          "smb encrypt" = "desired";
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
          "valid users" = "tim";
          "force user" = "tim";
          "force group" = "users";
          "create mask" = "0644";
          "directory mask" = "0755";
        };
      };
    };

    services.samba-wsdd = {
      enable = true;
      openFirewall = true;
    };

    systemd.tmpfiles.rules = [
      "d /srv/smb 0755 root root -"
      "d /srv/smb/share 0755 tim users -"
    ];
  };
}
