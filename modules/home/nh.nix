{
  flake.modules.homeManager.nh =
    { config, ... }:
    {
      programs.nh = {
        enable = true;
        flake = "${config.home.homeDirectory}/nix-gielinor";
        # The darwin nix.gc runs as root and only prunes the system profile. This prunes the
        # Home Manager generations, with the same policy (base/nix.nix).
        clean = {
          enable = true;
          dates = "weekly";
          extraArgs = [
            "--keep-since"
            "14d"
            "--keep"
            "3"
          ];
        };
      };
    };
}
