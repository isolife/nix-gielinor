{ inputs, ... }:

{
  flake.modules.nixos.base =
    { config, ... }:
    {
      nixpkgs = {
        hostPlatform = config.host.system;
        config.allowUnfree = true;
        # pkgs.unstable.<name> for the odd package that needs to be newer than the channel
        overlays = [
          (final: _prev: {
            unstable = import inputs.nixpkgs-unstable {
              inherit (final.stdenv.hostPlatform) system;
              config.allowUnfree = true;
            };
          })
        ];
      };
    };

  flake.modules.darwin.base =
    { config, ... }:
    {
      nixpkgs = {
        hostPlatform = config.host.system;
        config.allowUnfree = true;
        overlays = [
          (final: _prev: {
            unstable = import inputs.nixpkgs-unstable {
              inherit (final.stdenv.hostPlatform) system;
              config.allowUnfree = true;
            };
          })
        ];
      };
    };
}
