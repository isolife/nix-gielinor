{ config, ... }:

let
  top = config;
in
{
  # A Mac lists `kitty` once, among its darwin modules, and gets the app and its config.
  flake.modules.darwin.kitty =
    { config, ... }:
    {
      homebrew.casks = [ "kitty" ];
      home-manager.users.${config.host.user.name}.imports = [ top.flake.modules.homeManager.kitty ];
    };

  # On NixOS the app comes from nixpkgs.
  flake.modules.nixos.kitty =
    { config, ... }:
    {
      home-manager.users.${config.host.user.name}.imports = [ top.flake.modules.homeManager.kitty ];
    };

  # On the Mac the app is a Homebrew cask, so there's one copy in /Applications (the Dock and
  # macOS permissions point at it). Home Manager only configures it: its own copy would be a
  # second app in ~/Applications/Home Manager Apps that macOS tracks separately.
  # xterm-256color keeps Home Manager's early startup scripts (.zshenv, before /etc/zprofile
  # adds the nix store's terminfo paths) and ssh to other hosts working: both lack xterm-kitty.
  # Font (MesloLGM Nerd Font Mono, 16), colours and opacity come from Stylix (desktop/stylix.nix).
  flake.modules.homeManager.kitty = { pkgs, ... }: {
    programs.kitty = {
      enable = true;
      package = if pkgs.stdenv.hostPlatform.isDarwin then null else pkgs.kitty;
      settings = {
        term = "xterm-256color";
        confirm_os_window_close = 0;
        # For the ssh tab titles below. socket-only: programs on this Mac can use it through
        # the socket, but a host you ssh into can't send kitty commands over the terminal.
        allow_remote_control = "socket-only";
        listen_on = "unix:/tmp/kitty-{kitty_pid}";
        watcher = "ssh-tab-title.py";
      };
    };
    xdg.configFile."kitty/ssh-tab-title.py".source = ./kitty-ssh-tab-title.py;

    # While ssh runs, the tab reads "<alias> · <folder>" (loki · /etc): the alias as typed,
    # resolved by `ssh -G`, and the remote folder from `kitten ssh`, which brings kitty's shell
    # integration to the remote (cached in ~/.local/share/kitty-ssh-kitten there) to report
    # it. The watcher combines the two. `always` resets the tab after Ctrl-C too. Only for ssh
    # typed in kitty: git, make and scripts run the ssh binary.
    programs.zsh.initContent = ''
      ssh() {
        if [[ -z $KITTY_LISTEN_ON ]]; then
          command ssh "$@"
          return
        fi
        local kitten=''${commands[kitten]:-/Applications/kitty.app/Contents/MacOS/kitten}
        local host=$(command ssh -G "$@" 2>/dev/null | awk '$1 == "host" { print $2; exit }')
        "$kitten" @ set-user-vars "ssh_alias=''${host:-ssh}" 2>/dev/null
        "$kitten" @ set-tab-title -- "''${host:-ssh}" 2>/dev/null
        {
          "$kitten" ssh "$@"
        } always {
          "$kitten" @ set-user-vars ssh_alias 2>/dev/null
          "$kitten" @ set-tab-title 2>/dev/null
        }
      }
    '';
  };
}
