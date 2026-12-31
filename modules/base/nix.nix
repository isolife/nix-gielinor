{ inputs, ... }:

{
  flake.modules.nixos.base =
    { config, ... }:
    {
      nix = {
        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          auto-optimise-store = true;
          # Trusted = root-equivalent, and it is what lets `nix copy` push unsigned builds
          # from a builder. Fine for a key-only admin user on a homelab host.
          trusted-users = [
            "root"
            config.host.user.name
          ];
        };
        gc = {
          automatic = true;
          dates = "weekly";
          options = "--delete-older-than 14d";
        };
        registry.nixpkgs.flake = inputs.nixpkgs;
        nixPath = [ "nixpkgs=${inputs.nixpkgs}" ];
      };
    };

  flake.modules.darwin.base =
    { config, ... }:
    {
      nix = {
        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          trusted-users = [ config.host.user.name ]; # root is there by default
        };
        # Sunday 03:00. Home Manager generations are pruned by programs.nh.clean (home/nh.nix).
        gc = {
          automatic = true;
          interval = {
            Weekday = 0;
            Hour = 3;
            Minute = 0;
          };
          options = "--delete-older-than 14d";
        };
        optimise.automatic = true;
        registry.nixpkgs.flake = inputs.nixpkgs-darwin;
        nixPath = [ "nixpkgs=${inputs.nixpkgs-darwin}" ];
      };

      # The git commit, shown by darwin-version
      system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
    };
}
