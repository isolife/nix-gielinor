{
  # GitHub CLI. This machine's SSH key is on the GitHub account (ssh.nix), so gh
  # clones and pushes over SSH too. `gh auth login` once per machine.
  flake.modules.homeManager.gh = {
    programs.gh = {
      enable = true;
      settings.git_protocol = "ssh";
    };
  };
}
