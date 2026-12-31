{
  flake.modules.nixos.base =
    { config, ... }:
    {
      users.users.${config.host.user.name} = {
        isNormalUser = true;
        # No "docker" group on purpose: it is root without sudo. Use `sudo docker`.
        extraGroups = [ "wheel" ];
        openssh.authorizedKeys.keys = config.host.user.authorizedKeys;
      };

      # Key-only logins, and remote deploys cannot type a password
      security.sudo.wheelNeedsPassword = false;
    };

  flake.modules.darwin.base =
    { config, ... }:
    {
      users.users.${config.host.user.name} = {
        inherit (config.host.user) name;
        home = "/Users/${config.host.user.name}";
        isHidden = false;
      };

      # Whose Dock, defaults and Homebrew this is
      system.primaryUser = config.host.user.name;
    };
}
