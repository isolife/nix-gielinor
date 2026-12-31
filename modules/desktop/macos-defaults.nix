{
  # macOS settings (`defaults`, Dock, Finder, login window). The Dock's app list is per host.
  flake.modules.darwin.macosDefaults =
    { config, ... }:
    {
      # TouchID for sudo
      security.pam.services.sudo_local.touchIdAuth = true;

      # Stealth mode: no answer to pings or probes from the network. Signed apps are let in
      # automatically. Nix-built apps are ad-hoc signed, so macOS asks before they can listen,
      # and may ask again after an update changes the app.
      networking.applicationFirewall = {
        enable = true;
        enableStealthMode = true;
        allowSigned = true;
        allowSignedApp = true;
      };

      system = {
        startup.chime = false;

        # Options: https://nix-darwin.github.io/nix-darwin/manual/
        # More `defaults` keys: https://github.com/yannbertrand/macos-defaults
        defaults = {
          menuExtraClock.Show24Hour = true;

          NSGlobalDomain = {
            "com.apple.swipescrolldirection" = true; # natural scrolling
            "com.apple.sound.beep.feedback" = 0; # no beep on volume keys
            "com.apple.sound.beep.volume" = 0.0; # no beep sound
            "com.apple.mouse.tapBehavior" = 1; # tap to click, also at the login window
            AppleInterfaceStyle = "Dark";
            AppleKeyboardUIMode = 3; # full keyboard control
            ApplePressAndHoldEnabled = false;
            AppleMeasurementUnits = "Centimeters";
            AppleMetricUnits = 1;
            AppleTemperatureUnit = "Celsius";
            KeyRepeat = 2; # 120, 90, 60, 30, 12, 6, 2
            InitialKeyRepeat = 15; # 120, 94, 68, 35, 25, 15
            NSAutomaticSpellingCorrectionEnabled = true;
          };

          dock = {
            autohide = true;
            autohide-delay = 0.1;
            autohide-time-modifier = 0.20;
            show-recents = true;
            launchanim = true;
            orientation = "left";
            tilesize = 32;
            largesize = 92; # icon size on hover
            magnification = true;
            # Hot corners: 1 off, 2 Mission Control, 3 App windows, 4 Desktop,
            # 12 Notification Center, 13 Lock Screen, 14 Quick Note
            wvous-tl-corner = 1;
            wvous-tr-corner = 12;
            wvous-bl-corner = 2;
            wvous-br-corner = 3;
            persistent-others = [
              "${config.users.users.${config.host.user.name}.home}/Downloads"
            ];
          };

          controlcenter.BatteryShowPercentage = true;

          SoftwareUpdate.AutomaticallyInstallMacOSUpdates = true;

          finder = {
            CreateDesktop = false; # no icons on desktop
            FXDefaultSearchScope = "SCcf"; # search current folder
            FXEnableExtensionChangeWarning = false;
            FXPreferredViewStyle = "clmv"; # column view
            FXRemoveOldTrashItems = true; # empty trash after 30 days
            NewWindowTarget = "Home";
            ShowPathbar = true;
            ShowStatusBar = true;
          };

          trackpad = {
            Clicking = true; # tap to click
            TrackpadThreeFingerDrag = true;
            TrackpadRightClick = true;
          };

          loginwindow = {
            GuestEnabled = false;
            SHOWFULLNAME = false;
          };

          # The rest of automatic updates: check, download, and install security
          # responses; nix-darwin only has the macOS-install switch above
          CustomSystemPreferences."com.apple.SoftwareUpdate" = {
            AutomaticCheckEnabled = true;
            AutomaticDownload = true;
            CriticalUpdateInstall = true;
          };

          # Keys nix-darwin has no option for; inspect with `defaults read <domain>`
          CustomUserPreferences = {
            "com.apple.desktopservices" = {
              # No .DS_Store on network or USB volumes
              DSDontWriteNetworkStores = true;
              DSDontWriteUSBStores = true;
            };
            "com.apple.AdLib".allowApplePersonalizedAdvertising = false;
            "com.apple.ImageCapture".disableHotPlug = true;
            # Keep Gatekeeper's check on downloaded files. Set to true rather than removed:
            # nix-darwin never deletes a key, so the old `false` would stay behind.
            "com.apple.LaunchServices".LSQuarantine = true;
          };
        };
      };
    };
}
