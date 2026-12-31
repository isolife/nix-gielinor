{
  # NixOS's own disk: 1G ESP + LUKS (passphrase at every boot) with ext4. Windows is on another disk with its own ESP and is
  # never listed here.
  #
  # Disko WIPES `device`: the Samsung SSD 980 1TB. Windows is on the Kingston SNV2S500G. The name is built from the EUI-64 that
  # Windows shows as serial (0025_38D1_31A4_DFC9), not read on Linux yet. If it is wrong it does not exist, and the install stops.
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-eui.002538d131a4dfc9";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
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
            type = "luks";
            name = "cryptroot";
            settings.allowDiscards = true; # TRIM; shows which blocks are unused, not what is in them
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };
  };
}
