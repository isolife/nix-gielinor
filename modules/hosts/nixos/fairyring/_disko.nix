{
  # The layout bifrost was installed with (2026-11-08). Names must stay as they are: the fstab mounts
  # /dev/disk/by-partlabel/disk-main-root and disk-main-swap. This box is switched in place, never reformatted
  # from here; nixos-anywhere ran out of RAM on 961 MiB twice.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/vda"; # the 20 GB virtio disk
    content = {
      type = "gpt";
      partitions = {
        boot = {
          size = "1M";
          type = "EF02";
        };
        root = {
          end = "-1G";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
        swap = {
          size = "100%";
          content.type = "swap";
        };
      };
    };
  };
}
