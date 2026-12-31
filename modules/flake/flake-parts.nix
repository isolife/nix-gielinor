{ inputs, lib, ... }:

{
  # Gives us flake.modules.<class>.<name>: one feature = one file that can carry its
  # nixos, darwin and homeManager parts side by side.
  imports = [ inputs.flake-parts.flakeModules.modules ];

  config.systems = [
    "x86_64-linux"
    "aarch64-darwin"
  ];

  # flake-parts knows nixosConfigurations, not darwinConfigurations
  options.flake.darwinConfigurations = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    default = { };
  };
}
