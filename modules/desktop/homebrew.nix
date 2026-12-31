{ inputs, ... }:

{
  # Homebrew itself; each Mac lists its apps in hosts/darwin/<name>/_apps.nix
  flake.modules.darwin.homebrew =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.nix-homebrew.darwinModules.nix-homebrew ];

      nix-homebrew = {
        enable = true;
        enableRosetta = false;
        user = config.host.user.name;
        # Take over a hand-installed /opt/homebrew, keeping its installed packages
        autoMigrate = true;
        # Homebrew fetches taps and app versions itself: the list of apps is in git, their versions are not
        mutableTaps = true;
      };

      homebrew = {
        enable = true;
        # brew shellenv in /etc/zshrc, so brew-installed CLIs are on PATH
        enableZshIntegration = true;
        onActivation = {
          # Not here but as a separate step below: after updating itself, `brew bundle` restarts, and nix-homebrew's
          # wrapper then loses PATH, so it finds neither mas nor code (nix-homebrew#189, fix in PR #194)
          autoUpdate = false;
          upgrade = true;
          # Uninstalls every formula, cask and VS Code extension not listed here
          cleanup = "uninstall";
          extraFlags = [ "--verbose" ];
          # `code` (for the VS Code extensions) comes from its cask, in the Homebrew prefix
          extraEnv.PATH = lib.concatStringsSep ":" [
            "${config.homebrew.prefix}/bin"
            (lib.makeBinPath [ pkgs.mas ])
            "/usr/bin:/bin:/usr/sbin:/sbin"
          ];
        };
      };

      # With pinned taps (until 2026-12) Library/Taps was a symlink into the Nix store. Homebrew needs a real directory
      # it can write to. Runs before nix-homebrew's own setup (mkBefore = 500).
      system.activationScripts.homebrew.text = lib.mkMerge [
        (lib.mkOrder 400 ''
          taps="${config.homebrew.prefix}/Library/Taps"
          if [ -L "$taps" ]; then
            echo >&2 "replacing the $taps symlink with a directory"
            rm "$taps"
            /usr/bin/install -d -o ${config.host.user.name} -g admin -m 775 "$taps"
          fi
        '')
        # After nix-homebrew's setup (500), before `brew bundle` (1000). Offline: go on with the versions brew knows.
        (lib.mkOrder 600 ''
          echo >&2 "Homebrew update..."
          sudo --user=${config.host.user.name} --set-home ${config.homebrew.prefix}/bin/brew update --quiet \
            || echo >&2 "warning: brew update failed, continuing with the versions Homebrew already knows"
        '')
      ];
    };
}
