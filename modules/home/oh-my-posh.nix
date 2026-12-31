{
  # Prompt: path, git branch/state and the last command's time (zen.toml)
  flake.modules.homeManager.ohMyPosh =
    { host, ... }:
    {
      programs.oh-my-posh = {
        enable = true;
        enableZshIntegration = true;
        # The window title names this machine (the flake's host name, as in `ssh ops`), then
        # the folder. While ssh runs in kitty, the tab shows the remote host instead (kitty.nix).
        settings = builtins.fromTOML (builtins.readFile ./oh-my-posh-zen.toml) // {
          console_title_template = "${host.name} · {{ .Folder }}";
        };
      };
    };
}
