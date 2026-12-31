{ config, inputs, ... }:

let
  host = {
    name = "lumbridge";
    system = "aarch64-darwin";
    role = "desktop";
    user = {
      name = "iso";
      fullName = "Iso";
      email = "38397492+isolife@users.noreply.github.com"; # GitHub noreply address
      # ~/.ssh/id_ed25519.pub on this Mac: on GitHub, and allowed to log in on every server
      sshSigningKey = config.sshKeys.mac;
    };
    state = {
      darwin = 6;
      version = "26.05";
    };
  };
in
{
  # lumbridge: the owner's Mac (`MacOS` in nix-fleet until 2026-12, homelab/fleet/archive/mac.md). It builds and switches itself:
  # `just mac-build`, `just mac-switch`. ops can evaluate it, not build it.
  flake.darwinConfigurations.lumbridge = inputs.darwin.lib.darwinSystem {
    modules = with config.flake.modules.darwin; [
      base
      homebrew
      macosDefaults
      stylix
      kitty
      claude
      lumbridge
    ];
  };

  flake.modules.darwin.lumbridge = {
    imports = [ ./_apps.nix ];

    inherit host;

    home-manager.users.${host.user.name}.imports = with config.flake.modules.homeManager; [
      zsh
      ohMyPosh
      ssh
      git
      gh
      nh
      nixIndex
      direnv
      cli
    ];
  };
}
