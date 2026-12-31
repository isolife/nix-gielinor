{
  # Shared by every machine's user: servers, MacBooks, the desktop.
  flake.modules.homeManager.base = {
    programs.git.enable = true;
    programs.bash.enable = true;
  };
}
