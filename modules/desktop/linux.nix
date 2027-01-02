{
  # What every NixOS desktop needs on top of `base` + `hardening`, whatever the desktop environment is.
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # The servers have passwordless sudo and a trusted Nix user so that ops can deploy to them. Both make every program
      # running as the user root-equivalent, which is wrong on a machine with browsers and games. A desktop switches itself.
      security.sudo.wheelNeedsPassword = lib.mkForce true;
      nix.settings.trusted-users = lib.mkForce [ "root" ];

      programs.zsh.enable = true;
      users.users.${config.host.user.name} = {
        shell = pkgs.zsh;
        extraGroups = [ "networkmanager" ];
      };

      # Dotfiles Home Manager takes over are moved to *.hm-backup (the desktop writes its own GTK files)
      home-manager.backupFileExtension = "hm-backup";

      networking.networkmanager.enable = true;

      # English programs, Norwegian dates: 24-hour clock, day before month, week starts on Monday
      i18n.extraLocaleSettings.LC_TIME = "nb_NO.UTF-8";

      services.xserver.xkb.layout = "no";
      # The Norwegian layout at the disk passphrase prompt too
      console.earlySetup = true;

      services.pipewire = {
        enable = true;
        alsa.enable = true;
        alsa.support32Bit = true; # 32-bit games
        pulse.enable = true;
      };

      # eza's icons and the terminal need a Nerd Font
      fonts.packages = [ pkgs.nerd-fonts.meslo-lg ];
    };
}
