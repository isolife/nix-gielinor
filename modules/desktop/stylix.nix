{ inputs, ... }:

let
  # One theme for every desktop. Home Manager gets it through Stylix's
  # homeManagerIntegration.autoImport, so there's no separate HM module.
  theme =
    { pkgs, ... }:
    {
      stylix = {
        enable = true;
        base16Scheme = "${pkgs.base16-schemes}/share/themes/catppuccin-mocha.yaml";
        polarity = "dark";
        fonts = {
          # A Nerd Font, or eza's icons render as empty boxes; "Mono" keeps the icon glyphs
          # single-cell wide so the terminal grid stays aligned
          monospace = {
            package = pkgs.nerd-fonts.meslo-lg;
            name = "MesloLGM Nerd Font Mono";
          };
          sizes.terminal = 16;
        };
      };
      # Nothing here uses rofi, and Stylix's target still sets the renamed
      # programs.rofi.font, which warns on every build
      home-manager.sharedModules = [ { stylix.targets.rofi.enable = false; } ];
    };
in
{
  flake.modules.darwin.stylix = {
    imports = [
      inputs.stylix.darwinModules.stylix
      theme
    ];
  };

  flake.modules.nixos.stylix = {
    imports = [
      inputs.stylix.nixosModules.stylix
      theme
    ];
  };
}
