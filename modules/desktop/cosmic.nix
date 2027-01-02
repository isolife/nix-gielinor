{
  # COSMIC (System76) with its own login screen. Its panel, shortcuts and theme are set in COSMIC Settings and live in
  # ~/.config/cosmic, not in git. Stylix has no COSMIC target: it themes kitty and GTK apps only.
  flake.modules.nixos.cosmic =
    { lib, pkgs, ... }:
    let
      ron = builtins.toJSON; # a list of strings looks the same in COSMIC's format (RON)

      # Defaults for COSMIC, one file per setting. A choice made in COSMIC Settings is saved in ~/.config/cosmic and wins.
      defaults = {
        # Without input, in ms. COSMIC's own defaults are 15 and 30 minutes. Settings has no 20 minutes to show for the screen.
        "com.system76.CosmicIdle/v1/screen_off_time" = "Some(1200000)"; # 20 minutes
        "com.system76.CosmicIdle/v1/suspend_on_ac_time" = "Some(3600000)"; # 1 hour

        "com.system76.CosmicAppletTime/v1/military_time" = "true"; # 24-hour clock
        "com.system76.CosmicAppletTime/v1/first_day_of_week" = "0"; # Monday

        # The dock: these apps, and only the search button beside them. COSMIC's first-time setup saves its own plugins_center in
        # ~/.config/cosmic, so that file has to be deleted once for this one to count.
        "com.system76.CosmicAppList/v1/favorites" = ron [
          "brave-browser"
          "com.system76.CosmicFiles"
          "kitty"
          "md.obsidian.Obsidian"
          "spotify"
          "steam"
        ];
        "com.system76.CosmicPanel.Dock/v1/plugins_center" = "Some(${
          ron [
            "com.system76.CosmicPanelLauncherButton"
            "com.system76.CosmicAppList"
          ]
        })";

        "com.system76.CosmicComp/v1/xkb_config" = ''
          (
              rules: "",
              model: "",
              layout: "no",
              variant: "winkeys",
              options: None,
              repeat_delay: 600,
              repeat_rate: 25,
          )
        '';
      };
    in
    {
      services.desktopManager.cosmic.enable = true;
      services.displayManager.cosmic-greeter.enable = true;

      environment.systemPackages = lib.mapAttrsToList (
        # hiPrio: the COSMIC packages ship some of the same files
        path: text: lib.hiPrio (pkgs.writeTextDir "share/cosmic/${path}" text)
      ) defaults;
    };
}
