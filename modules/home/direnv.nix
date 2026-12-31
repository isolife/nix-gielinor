{
  # Loads a repo's dev shell on `cd` (an .envrc with `use flake`);
  # nix-direnv caches it so it isn't re-evaluated every time
  flake.modules.homeManager.direnv = {
    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
      # Just "direnv: loading …", not the dev shell's long list of exported variables
      config.global.hide_env_diff = true;
    };
  };
}
