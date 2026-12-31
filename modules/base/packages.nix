{
  flake.modules.nixos.base =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        git
        rsync
        curl
        jq
        ripgrep
        btop
        tmux
        vim
      ];
    };
}
