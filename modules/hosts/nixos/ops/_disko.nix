{
  # One virtio-scsi disk (Proxmox ssdpool): 512M ESP + ext4 root. Everything on this host is rebuildable from this repo
  # except ~/.ssh (its own key), ~/.config/rclone and the git checkouts, which are in git or are copied by hand.
  # by-id name is Proxmox's drive slot, so it does not move when the kernel renumbers sdX.
  disko.devices.disk.main = {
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
}
