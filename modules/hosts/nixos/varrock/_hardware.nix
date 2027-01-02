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

  # Gigabyte B550: the PCIe ports for the NVMe disk and the graphics card wake the PC right after it goes to sleep.
  # They may no longer wake it. Same rule as nixos-hardware's gigabyte/b550.
  # The Logitech receiver may not either: a touch of the mouse woke the PC. The MX Keys keyboard is on the same receiver, so
  # only the Keychron keyboard and the power button wake it. `bind` too, because usbhid turns wakeup on when it loads.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x1022", ATTR{device}=="0x1483", ATTR{power/wakeup}="disabled"
    ACTION=="add|bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="046d", ATTR{idProduct}=="c52b", ATTR{power/wakeup}="disabled"
  '';

  # Windows keeps the hardware clock in local time; without this its clock is off after every boot of NixOS
  time.hardwareClockInLocalTime = true;
}
