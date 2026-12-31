{
  # RuneLite + Bolt in the browser (noVNC) and over native VNC, moved from loki (wave 6, 2026-12-20).
  # Same design as loki's modules/hosts/nixos/loki/runelite.nix (nix-fleet): the container is the stock
  # jlesage desktop (stacks/runelite/compose.yaml); Bolt, RuneLite and the helper scripts come from this host's
  # Nix store, mounted read-only, handed to compose as store paths through fleet.stacks.runelite.environment.
  # A nixpkgs bump changes those paths, which reloads the stack (reloadTriggers).
  # Bolt and RuneLite come from nixpkgs-unstable: the channel's Bolt (0.21) is older than the profile (0.24 on loki).
  flake.modules.nixos.wizardtower =
    { lib, pkgs, ... }:
    let
      up = pkgs.unstable;
      # nixpkgs wraps Bolt in a bubblewrap FHS environment, which can't start inside Docker (no user namespaces).
      # Handing back the wrapper's arguments instead of building it gives the Bolt inside and its runtime libraries.
      fhs = up.bolt-launcher.override { buildFHSEnv = args: args; };
      fhsPkgs = fhs.targetPkgs up;
      bolt = lib.head fhsPkgs;
      libPath = lib.makeLibraryPath (lib.tail fhsPkgs);

      # A fixed path inside the container, so Bolt's saved setting survives nixpkgs updates
      jar = "/opt/runelite/RuneLite.jar";
      pidFile = "/tmp/bolt.pid";

      # Nix programs on an Ubuntu root: fonts and zoneinfo aren't where they look
      nixEnv = ''
        export FONTCONFIG_FILE=${
          pkgs.makeFontsConf {
            fontDirectories = [
              pkgs.dejavu_fonts
              pkgs.liberation_ttf
            ];
          }
        }
        export TZDIR=${pkgs.tzdata}/share/zoneinfo
      '';

      firefox = pkgs.writeShellScript "runelite-firefox" ''
        ${nixEnv}
        exec ${pkgs.firefox}/bin/firefox "$@"
      '';

      # Bolt's defaults, with RuneLite pointed at nixpkgs' jar. Only seeds a new install; Bolt owns the file after.
      boltConfig = pkgs.writeText "launcher.json" (
        builtins.toJSON {
          use_dark_theme = true;
          rs_plugin_loader = false;
          close_after_launch = false;
          check_announcements = true;
          fetch_rss_feeds = true;
          flatpak_rich_presence = false;
          runelite_use_custom_jar = true;
          use_custom_rs_config_uri = false;
          discard_expired_sessions = true;
          rs_launch_command = null;
          osrs_launch_command = null;
          runelite_custom_jar = jar;
          runelite_launch_command = null;
          hdos_launch_command = null;
          selected = {
            game = "osrs";
            client = "RuneLite";
            user_id = null;
          };
          userDetails = { };
        }
      );

      # Chromium's sandbox needs root or user namespaces, and Docker's /dev/shm is small
      startapp = pkgs.writeShellScript "runelite-startapp" ''
        ${nixEnv}
        export LD_LIBRARY_PATH=${libPath}
        # Bolt opens links with xdg-open, which hands them to $BROWSER
        export PATH=${lib.makeBinPath [ pkgs.xdg-utils ]}:$PATH

        conf="$XDG_CONFIG_HOME/bolt-launcher/launcher.json"
        [ -e "$conf" ] || install -Dm644 ${boltConfig} "$conf"

        # Chromium's profile lock names the container that took it; a new container would be refused the profile
        # as in use "on another computer". Only this script starts Bolt, so a lock found here is always stale.
        rm -f "$XDG_DATA_HOME"/bolt-launcher/CefCache/Singleton*

        echo $$ > ${pidFile}
        exec ${bolt}/bin/${bolt.name} --no-sandbox --disable-dev-shm-usage
      '';

      # Bolt is the supervised app (KEEP_APP_RUNNING=1), so killing it restarts it. RuneLite keeps running.
      boltCtl = pkgs.writeShellScript "bolt-ctl" ''
        notify() { /opt/base/bin/notify-send "Bolt" "$1" >/dev/null 2>&1 || true; }

        pid=$(cat ${pidFile} 2>/dev/null)
        if [ -n "$pid" ] && grep -qa bolt-launcher "/proc/$pid/cmdline" 2>/dev/null; then
          notify "Restarting..."
          kill "$pid"
          for _ in $(seq 30); do
            sleep 0.5
            [ "$(cat ${pidFile} 2>/dev/null)" != "$pid" ] && exit 0
          done
        fi
        notify "Starting..."
        setsid /startapp.sh >/dev/null 2>&1 &
      '';

      # A synced profile can bring another PC's window size with "Lock window size" on; remove the hints so
      # Openbox may maximize it. RuneLite sets them again at its next start.
      fitRunelite = pkgs.writeShellScript "runelite-fit" ''
        xdotool=${pkgs.xdotool}/bin/xdotool
        win="" area=0
        for w in $($xdotool search --onlyvisible --class '^net-runelite-client-RuneLite$'); do
          case "$($xdotool getwindowname "$w")" in RuneLite*) ;; *) continue ;; esac
          eval "$($xdotool getwindowgeometry --shell "$w")"
          if [ $((WIDTH * HEIGHT)) -gt "$area" ]; then
            win=$w area=$((WIDTH * HEIGHT))
          fi
        done
        if [ -z "$win" ]; then
          /opt/base/bin/notify-send "RuneLite" "It isn't open" >/dev/null 2>&1
          exit 0
        fi
        xprop=${pkgs.xprop}/bin/xprop
        for _ in 1 2 3 4 5; do
          $xprop -id "$win" -remove WM_NORMAL_HINTS -remove _MOTIF_WM_HINTS
          $xdotool windowstate --add MAXIMIZED_VERT "$win"
          $xdotool windowstate --add MAXIMIZED_HORZ "$win"
          sleep 0.3
          case "$($xprop -id "$win" _NET_WM_STATE)" in
            *MAXIMIZED_VERT*MAXIMIZED_HORZ* | *MAXIMIZED_HORZ*MAXIMIZED_VERT*) exit 0 ;;
          esac
        done
        /opt/base/bin/notify-send "RuneLite" "Couldn't resize the window" >/dev/null 2>&1
      '';

      # No panel or titlebars: this menu (Ctrl+Alt+W) raises windows, restarts Bolt, opens a browser
      menu = pkgs.writeText "runelite-menu.xml" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <openbox_menu xmlns="http://openbox.org/3.4/menu">
          <menu id="root-menu" label="Window">
            <menu id="client-list-combined-menu"/>
            <separator/>
            <item label="Restart Bolt">
              <action name="Execute"><command>${boltCtl}</command></action>
            </item>
            <item label="Firefox">
              <action name="Execute"><command>${firefox}</command></action>
            </item>
            <item label="Fit RuneLite to Screen">
              <action name="Execute"><command>${fitRunelite}</command></action>
            </item>
            <separator/>
            <item label="Close Active Window">
              <action name="Execute"><command>${pkgs.xdotool}/bin/xdotool getactivewindow windowquit</command></action>
            </item>
          </menu>
        </openbox_menu>
      '';

      # Edits to the image's own files at every start (before 10-openbox.sh renders rc.xml). A pattern that no
      # longer matches only logs a warning.
      tweaks = pkgs.writeScript "runelite-tweaks.sh" ''
        #!/bin/sh
        rc=/opt/base/etc/openbox/rc.xml.template
        ui=/opt/noVNC/app/ui.js
        patch() {
            grep -qF -- "$2" "$1" && return 0
            sed -i -e "$3" "$1"
            grep -qF -- "$2" "$1" || echo "runelite-tweaks: nothing in $1 matched $3"
        }
        patch "$rc" 'C-A-w' 's#<mouse>#<keyboard>\n  <keybind key="C-A-w">\n    <action name="ShowMenu"><menu>root-menu</menu></action>\n  </keybind>\n</keyboard>\n\n<mouse>#'
        patch "$ui" "let resize = 'scale';" "s/let resize = 'remote';/let resize = 'scale';/"
        patch "$ui" "readSetting('audio_enabled', '1')" "s/readSetting('audio_enabled', '0')/readSetting('audio_enabled', '1')/"
        patch "$ui" "'mousedown', 'touchstart', 'keydown'" "s/\['pointerdown', 'touchstart'\]/['pointerdown', 'mousedown', 'touchstart', 'keydown']/"
        patch "$ui" "once: true, capture: true" "s/}, { once: true });/}, { once: true, capture: true });/"
        exit 0
      '';

      # Java Sound talks ALSA; this sends it to the image's PulseAudio (WEB_AUDIO)
      asound = pkgs.writeText "asound.conf" ''
        pcm_type.pulse {
          libs.native = ${pkgs.alsa-plugins}/lib/alsa-lib/libasound_module_pcm_pulse.so ;
        }
        pcm.!default { type pulse }
        ctl_type.pulse {
          libs.native = ${pkgs.alsa-plugins}/lib/alsa-lib/libasound_module_ctl_pulse.so ;
        }
        ctl.!default { type pulse }
      '';
    in
    {
      fleet.stacks.runelite = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/runelite.yaml;
        environment = {
          DOMAIN = "local.isocloud.xyz";
          RL_FIREFOX = "${firefox}";
          RL_STARTAPP = "${startapp}";
          RL_MENU = "${menu}";
          RL_TWEAKS = "${tweaks}";
          RL_ASOUND = "${asound}";
          RL_CACERT = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          RL_JAR = "${up.runelite}/share/RuneLite.jar";
          RL_JAR_PATH = jar;
        };
      };
    };
}
