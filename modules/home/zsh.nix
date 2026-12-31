{
  # /etc/zshrc with the nix paths. The login shell stays macOS's /bin/zsh: nix-darwin only
  # sets `users.users.<name>.shell` for users in `users.knownUsers`, and this one isn't
  flake.modules.darwin.base.programs.zsh.enable = true;

  flake.modules.homeManager.zsh = {
    programs.zsh = {
      enable = true;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;
      enableCompletion = true;
      # A pasted `cmd # comment` is a comment, not extra arguments to cmd
      setOptions = [ "INTERACTIVE_COMMENTS" ];
      # /etc/zshrc and brew shellenv can add the same PATH entries twice; -U keeps them unique
      envExtra = "typeset -U path PATH";
      # Brew's osxphotos formula installs its own completion script outside the nix store.
      # Default-priority initContent runs after enableCompletion's compinit, so compdef exists by now.
      initContent = ''
        [[ -f "$HOME/.local/share/osxphotos/shell-completion/osxphotos-completion.zsh" ]] &&
          source "$HOME/.local/share/osxphotos/shell-completion/osxphotos-completion.zsh"
      '';
      history = {
        size = 100000;
        save = 100000;
        share = true; # one history across open terminals
        extended = true; # timestamps
        ignoreAllDups = true;
        ignoreSpace = true; # a leading space keeps a command out of history
        expireDuplicatesFirst = true;
      };
      shellAliases = {
        rm = "rm -i";
        cp = "cp -i";
        mv = "mv -i";
        # ls/ll/la/lt/lla come from the eza module
        l = "eza --classify";
        ga = "git add .";
        gc = "git commit -m";
        gp = "git push";
        gl = "git pull";
        ".." = "cd ..";
        "..." = "cd ../..";
        "...." = "cd ../../..";
      };
    };
  };
}
