{ inputs, ... }:

{
  flake.modules.homeManager.nixIndex = {
    imports = [ inputs.nix-index-database.homeModules.nix-index ];

    programs.nix-index = {
      enable = true;
      enableZshIntegration = true;
    };
    # `, <command>` runs any program from nixpkgs without installing it
    programs.nix-index-database.comma.enable = true;
  };
}
