{
  # COSMIC (System76) with its own login screen. Its panel, shortcuts and theme are set in COSMIC Settings and live in
  # ~/.config/cosmic, not in git. Stylix has no COSMIC target: it themes kitty and GTK apps only.
  flake.modules.nixos.cosmic = {
    services.desktopManager.cosmic.enable = true;
    services.displayManager.cosmic-greeter.enable = true;
  };
}
