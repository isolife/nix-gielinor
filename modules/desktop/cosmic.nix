{
  # COSMIC (System76) with its own login screen. Its panel, shortcuts and theme are set in COSMIC Settings and live in
  # ~/.config/cosmic, not in git. Stylix has no COSMIC target: it themes kitty and GTK apps only.
  flake.modules.nixos.cosmic =
    { pkgs, ... }:
    {
      services.desktopManager.cosmic.enable = true;
      services.displayManager.cosmic-greeter.enable = true;

      # Defaults for COSMIC, one file per setting. A choice made in COSMIC Settings is saved in ~/.config/cosmic and wins.
      environment.systemPackages = [
        # Suspend after 1 hour without input (in ms; COSMIC's own default is 30 minutes)
        (pkgs.writeTextDir "share/cosmic/com.system76.CosmicIdle/v1/suspend_on_ac_time" "Some(3600000)")
      ];
    };
}
