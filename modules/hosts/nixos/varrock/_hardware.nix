{ config, lib, ... }:

{
  # TODO at install: compare with `nixos-generate-config --show-hardware-config` on the PC. These modules are the usual set for
  # a desktop board, not read from this one. CPU microcode for both makers, because the CPU is not known yet.
  boot.initrd.availableKernelModules = [
    "ahci"
    "nvme"
    "sd_mod"
    "usb_storage"
    "usbhid"
    "xhci_pci"
  ];
  boot.kernelModules = [
    "kvm-amd"
    "kvm-intel"
  ];
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 10;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # Windows keeps the hardware clock in local time; without this its clock is off after every boot of NixOS
  time.hardwareClockInLocalTime = true;
}
