{
  # Two virtio-scsi disks, both from Proxmox's ssdpool (the SSD mirror):
  #   scsi0  80G   GPT: 512M ESP + ext4 root. Rebuildable: the OS comes from this repo.
  #   scsi1 100G   one ext4 filesystem, mounted at /var/lib/stacks: every stack's persistent data.
  # scsi2 (2 TB media disk, /data) is not managed here: it is existing data, mounted nofail in default.nix.
  # Keeping state off the root disk means root can be re-installed (nixos-anywhere) without
  # touching it, and the data disk can be backed up or restored on its own.
  # by-id names are Proxmox's drive slots, so they do not move when the kernel renumbers sdX.
  disko.devices.disk = {
    main = {
      type = "disk";
      device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi0";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };

    data = {
      type = "disk";
      device = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi1";
      content = {
        type = "filesystem";
        format = "ext4";
        mountpoint = "/var/lib/stacks";
        mountOptions = [ "noatime" ];
      };
    };
  };
}
