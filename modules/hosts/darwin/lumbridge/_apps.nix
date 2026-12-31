# What is installed on this Mac. Deleting a line from brews, casks or vscode UNINSTALLS it on the next switch
# (cleanup = "uninstall" in desktop/homebrew.nix); App Store apps are never uninstalled.
{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    # Terminal
    fastfetch-unwrapped # System info
    ghostscript # PostScript/PDF
    tree
    wget

    # Dev
    age # keys for the sops secrets files
    docker-client # CLI only, no daemon
    docker-compose
    git-extras
    just # this repo's recipes
    legit # Git workflow CLI
    uv # Python packages/envs

    # macOS
    wireguard-tools
  ];

  # eza's icons and the terminal need a Nerd Font
  fonts.packages = [ pkgs.nerd-fonts.meslo-lg ];

  homebrew = {
    # Homebrew 6 refuses formulae from third-party taps unless they're trusted
    taps =
      map
        (name: {
          inherit name;
          trusted = true;
        })
        [
          "rhettbull/osxphotos"
          "steipete/tap"
        ];
    # Mac-only, or too slow to update in a stable nixpkgs. Other command-line tools come from Nix (above).
    brews = [
      "git-flow-next"
      "imessage-exporter"
      "mcp-proxy" # Streamable HTTP <-> stdio MCP bridge
      "mole" # Mac cleaner (nixpkgs' mole is an unrelated SSH tunnel tool)
      "rhettbull/osxphotos/osxphotos"
      "steipete/tap/remindctl"
    ];
    # kitty and claude-code are not here: home/kitty.nix and home/claude.nix hold both their cask and their config.
    # Every other GUI app: the vendor's signed app, which updates itself and keeps its macOS permissions
    casks = [
      "1password"
      "betterdisplay"
      "brave-browser"
      "claude" # Claude desktop app
      "etcher"
      "github" # GitHub Desktop
      "jagex" # Jagex Launcher
      "mos"
      "musicbrainz-picard"
      "obsidian"
      "omniwm" # tiling window manager; only one window manager at a time. Quit it before a switch that upgrades it
      "openlogi"
      "runelite"
      "spotify"
      "sublime-text"
      "visual-studio-code"
      "vorssaint"
    ];
    # Safari extensions and a few apps only ship through the App Store
    masApps = {
      "1Password for Safari" = 1569813296;
      "Noir Dark Mode for Safari" = 1592917505;
      "PhotoSweeper" = 463362050;
      "SponsorBlock for Safari" = 1573461917;
      "uBlock Origin Lite" = 6745342698;
      "WireGuard" = 1451685025;
    };
    # Installed with the `code` CLI from the visual-studio-code cask
    vscode = [
      "anthropic.claude-code"
      "atomicspirit.nix-embedded-highlighter"
      "ecmel.vscode-html-css"
      "esbenp.prettier-vscode"
      "github.vscode-github-actions"
      "glenn2223.live-sass"
      "jnoortheen.nix-ide"
      "kdl-org.kdl"
      "mkhl.direnv"
      "ms-azuretools.vscode-containers"
      "ms-python.debugpy"
      "ms-python.isort"
      "ms-python.python"
      "ms-python.vscode-pylance"
      "ms-python.vscode-python-envs"
      "ms-toolsai.jupyter"
      "ms-toolsai.jupyter-keymap"
      "ms-toolsai.jupyter-renderers"
      "ms-toolsai.vscode-jupyter-cell-tags"
      "ms-toolsai.vscode-jupyter-slideshow"
      "ms-vscode-remote.remote-containers"
      "ms-vscode-remote.remote-ssh"
      "ms-vscode-remote.remote-ssh-edit"
      "ms-vscode.remote-explorer"
      "nagybotond.andromeda-but-darker" # the colour theme (workbench.colorTheme)
      "ritwickdey.liveserver"
      "svelte.svelte-vscode"
      "tamasfe.even-better-toml"
      "vscode-icons-team.vscode-icons"
      "yangtangwu.html-to-markdown"
    ];
  };

  system.defaults.dock.persistent-apps = [
    { app = "/Applications/Brave Browser.app"; }
    { app = "/System/Applications/Messages.app"; }
    { app = "/Applications/Obsidian.app"; }
    { app = "/Applications/kitty.app"; }
    { app = "/Applications/Spotify.app"; }
    { app = "/System/Applications/Photos.app"; }
    { app = "/Applications/1Password.app"; }
    { app = "/System/Applications/System Settings.app"; }
  ];
}
