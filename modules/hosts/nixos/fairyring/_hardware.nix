{ modulesPath, ... }:

{
  # RackNerd KVM (SolusVM): BIOS boot, one virtio disk (vda). No guest-agent channel, so no services.qemuGuest.
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  # GRUB in the disk's EF02 partition (_disko.nix); disko sets boot.loader.grub.devices
  boot.loader.grub.enable = true;

  # zram (fleet base) plus the 1 GB swap partition: the containers use most of the RAM
}
