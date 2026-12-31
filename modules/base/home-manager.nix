{ inputs, config, ... }:

let
  top = config;
in
{
  flake.modules.nixos.base =
    { config, ... }:
    {
      imports = [ inputs.home-manager.nixosModules.home-manager ];

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        extraSpecialArgs = { inherit (config) host; };
        users.${config.host.user.name} = {
          imports = [ top.flake.modules.homeManager.base ];
          home.stateVersion = config.host.state.version;
        };
      };
    };

  flake.modules.darwin.base =
    { config, ... }:
    {
      imports = [ inputs.home-manager.darwinModules.home-manager ];

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        # Dotfiles Home Manager takes over are moved to *.hm-backup
        backupFileExtension = "hm-backup";
        extraSpecialArgs = { inherit (config) host; };
        users.${config.host.user.name} = {
          imports = [ top.flake.modules.homeManager.base ];
          home.stateVersion = config.host.state.version;
        };
      };
    };
}
