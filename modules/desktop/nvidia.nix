{
  # NVIDIA, current driver with the open kernel modules: RTX cards and the GTX 16 series.
  # GTX 9xx/10xx need the older branch instead, set in the host file:
  #   hardware.nvidia = { branch = "legacy_580"; open = false; };
  flake.modules.nixos.nvidia =
    { lib, ... }:
    {
      services.xserver.videoDrivers = [ "nvidia" ]; # also selects the driver for Wayland
      hardware.graphics.enable = true;
      hardware.nvidia = {
        modesetting.enable = true;
        open = lib.mkDefault true;
      };
    };
}
