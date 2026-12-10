{
  flake.diskoConfigurations.optiplex3000 = {
    disko.devices = {
      disk.main = {
        device = "/dev/disk/by-id/ata-Vi550_S3_SSD_4935252083714985";
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              priority = 1;
              size = "1G";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = ["umask=0077"]; # security measurements only root can edit /boot
              };
            };
            swap = {
              size = "8G";
              content = {
                type = "swap";
              };
            };
            bcachefs = {
              size = "100%";
              content = {
                type = "bcachefs";
                filesystem = "pool";
                label = "ssd";
              };
            };
          };
        };
      };
      bcachefs_filesystems = {
        pool = {
          type = "bcachefs_filesystem";
          mountpoint = "/";
          mountOptions = ["noatime"];
          extraFormatArgs = [
            "--compression=zstd"
            "--background_compression=zstd"
          ];
        };
      };
    };
  };
}
