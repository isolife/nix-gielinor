# What is installed on varrock. Already there from other modules: git, curl, rsync, ripgrep, jq, btop (base/packages.nix);
# kitty and claude-code (home/kitty.nix, home/claude.nix); bat, eza, fzf, zoxide (home/cli.nix).
# Something you need once: `, <command>` runs it from nixpkgs without installing it (`, tor-browser`).
{
  config,
  lib,
  pkgs,
  ...
}:

{
  programs = {
    steam.enable = true;
    localsend.enable = true; # opens port 53317, listed in hardening.allowed*Ports
    _1password.enable = true;
    _1password-gui = {
      enable = true;
      polkitPolicyOwners = [ config.host.user.name ]; # unlock with the login password
    };
  };

  # Default browser. A choice made on the PC is saved in ~/.config/mimeapps.list and wins.
  xdg.mime.defaultApplications = lib.genAttrs [
    "text/html"
    "application/xhtml+xml"
    "x-scheme-handler/http"
    "x-scheme-handler/https"
  ] (_: "brave-browser.desktop");

  environment.systemPackages = with pkgs; [
    # Browsers
    brave
    google-chrome
    librewolf

    # Work and notes
    libreoffice
    obsidian
    vscode

    # Media and chat
    obs-studio
    spotify
    vesktop
    vlc

    # Games. RuneLite and Bolt (logs in with a Jagex account) from unstable, like the RuneLite stack on wizardtower
    heroic
    unstable.bolt-launcher
    unstable.runelite

    # Terminal
    fastfetch
    ffmpeg
    just # this repo's recipes
    lazygit
    wget
  ];
}
