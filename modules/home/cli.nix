{
  # Small command-line tools with shell integration
  flake.modules.homeManager.cli = {
    programs = {
      # cat with syntax highlighting and paging; `cat` itself is left alone
      bat.enable = true;
      # Ctrl-R (history), Ctrl-T (files), Alt-C (cd)
      fzf.enable = true;
      # `z <part of a path>` jumps to frequently used directories
      zoxide.enable = true;
      # ls replacement; its zsh integration owns the ls/ll/la/lt/lla aliases (don't set them in zsh.nix)
      eza = {
        enable = true;
        git = true;
        icons = "auto"; # needs a Nerd Font (Stylix's font)
      };
    };
  };
}
