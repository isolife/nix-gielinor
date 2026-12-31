{
  # fleet.alerts: a timer (every 15 min) that sends an ntfy message when a filesystem passes a usage threshold, a systemd unit is
  # failed, memory runs short (MemAvailable, swap or sustained memory pressure from /proc/pressure/memory) or the OOM killer fired. One message per problem and `repeatHours`, and a short "back to normal" message when it clears. The publish token is a
  # sops secret (key ntfy_alert_token in fleet.alerts.secretFile): a dedicated, revocable token of the write-only ntfy user `homelab`.
  # Test:  sudo fleet-alerts --test     Try the thresholds: sudo FLEET_ALERTS_THRESHOLD=1 FLEET_ALERTS_STATE=/tmp/fa fleet-alerts
  flake.modules.nixos.alerts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.fleet.alerts;
      script = pkgs.writeShellScriptBin "fleet-alerts" ''
        set -u
        export PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.curl
            pkgs.gawk
            pkgs.gnused
            pkgs.systemd
          ]
        }
        host=${config.networking.hostName}
        state=''${FLEET_ALERTS_STATE:-/var/lib/fleet-alerts}
        threshold=''${FLEET_ALERTS_THRESHOLD:-${toString cfg.threshold}}
        repeat=$(( ${toString cfg.repeatHours} * 3600 ))
        mkdir -p "$state"
        token=$(cat ${config.sops.secrets.ntfy_alert_token.path})
        # send <title> <message> <priority> <tags>
        send() {
          curl -fsS --max-time 20 -H "Authorization: Bearer $token" -H "Title: $1" -H "Priority: $3" -H "Tags: $4" \
            -d "$2" ${cfg.url}/${cfg.topic} >/dev/null
        }
        if [ "''${1:-}" = "--test" ]; then
          send "fleet-alerts test: $host" "Test message from $host. If you can read this, alerts from this host reach ntfy." default white_check_mark \
            && echo "test message sent"
          exit
        fi
        rc=0
        age() { echo $(( $(date +%s) - $(stat -c %Y "$1") )); }

        # filesystems
        while read -r pc avail target; do
          pc=''${pc%\%}
          f="$state/disk-$(printf %s "$target" | tr -c 'A-Za-z0-9' _)"
          if [ "$pc" -ge "$threshold" ]; then
            if [ ! -f "$f" ] || [ "$(age "$f")" -ge "$repeat" ]; then
              if send "$host: $target is $pc% full" "$target on $host is $pc% full, $avail MiB free (alert threshold $threshold%)." high warning,floppy_disk; then
                touch "$f"; else rc=1; fi
            fi
          elif [ -f "$f" ]; then
            if send "$host: $target is back to $pc%" "$target on $host dropped below $threshold%." default white_check_mark; then
              rm -f "$f"; else rc=1; fi
          fi
        done < <(df --output=pcent,avail,target -B1M -x tmpfs -x devtmpfs -x overlay -x squashfs -x ramfs -x efivarfs | tail -n +2)
        ${lib.optionalString cfg.memory ''
          # memory: low MemAvailable or (nearly) full swap. Both mean the kernel is about to start killing processes.
          read -r mavail mtotal stotal sfree < <(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} /^SwapTotal:/{st=$2} /^SwapFree:/{sf=$2}
            END {print int(a/1024), int(t/1024), int(st/1024), int(sf/1024)}' /proc/meminfo)
          mpc=$(( mavail * 100 / mtotal ))
          spc=0; [ "$stotal" -gt 0 ] && spc=$(( (stotal - sfree) * 100 / stotal ))
          fm="$state/memory"
          # zram swap stays full long after the pressure is gone, so full swap counts only while available memory is also low (< 2x).
          if [ "$mpc" -lt ${toString cfg.memAvailPercent} ] || { [ "$spc" -ge ${toString cfg.swapPercent} ] && [ "$mpc" -lt $(( ${toString cfg.memAvailPercent} * 2 )) ]; }; then
            if [ ! -f "$fm" ] || [ "$(age "$fm")" -ge "$repeat" ]; then
              if send "$host: memory is short" "$host has $mavail of $mtotal MiB available ($mpc%), swap $spc% used. Alert when available < ${toString cfg.memAvailPercent}%, or swap >= ${toString cfg.swapPercent}% with available < 2x that." high warning; then
                touch "$fm"; else rc=1; fi
            fi
          elif [ -f "$fm" ]; then
            if send "$host: memory back to normal" "$host has $mavail MiB available ($mpc%), swap $spc% used." default white_check_mark; then
              rm -f "$fm"; else rc=1; fi
          fi
          # OOM kills since the last run (kernel journal, cursor kept in the state dir; also catches container memory-limit kills)
          kills=$(journalctl -k -q --no-pager -o cat --cursor-file="$state/oom-cursor" -g 'Killed process' 2>/dev/null \
            | sed -E 's/.*Killed process [0-9]+ \(([^)]*)\).*/\1/' | sort | uniq -c | awk '{printf "%s%s x%s", (NR>1?", ":""), $2, $1}')
          if [ -n "$kills" ]; then
            send "$host: OOM killer fired" "The kernel killed processes on $host for lack of memory: $kills" high skull || rc=1
          fi
          # memory pressure (PSI): the share of the last 5 minutes in which at least one task stalled waiting for memory.
          # Sustained stalls mean the box is too small even before anything is killed. Skipped when PSI is not available.
          psi_thr=''${FLEET_ALERTS_PSI:-${toString cfg.psiPercent}}
          psi_file=''${FLEET_ALERTS_PSI_FILE:-/proc/pressure/memory}
          if [ "$psi_thr" -gt 0 ] && [ -r "$psi_file" ]; then
            psi=$(awk '/^some/ { for (i = 1; i <= NF; i++) if ($i ~ /^avg300=/) { sub(/^avg300=/, "", $i); print $i } }' "$psi_file")
            psi10=$(awk -v v="''${psi:-0}" 'BEGIN { printf "%d", v * 10 }')
            fp="$state/memory-pressure"
            if [ "$psi10" -ge $(( psi_thr * 10 )) ]; then
              if [ ! -f "$fp" ] || [ "$(age "$fp")" -ge "$repeat" ]; then
                if send "$host: memory pressure" "Tasks on $host stalled waiting for memory in $psi% of the last 5 minutes (alert at $psi_thr%). The VM is likely too small for its load." high warning; then
                  touch "$fp"; else rc=1; fi
              fi
            elif [ -f "$fp" ]; then
              if send "$host: memory pressure gone" "Memory stalls on $host are back to $psi% (5 minute average)." default white_check_mark; then
                rm -f "$fp"; else rc=1; fi
            fi
          fi
        ''}
        ${lib.optionalString cfg.failedUnits ''
          # failed units
          failed=$(systemctl --failed --no-legend --plain | awk '{print $1}' | sort | paste -sd' ' -)
          fl="$state/failed-units"
          if [ -n "$failed" ]; then
            if [ ! -f "$fl" ] || [ "$(cat "$fl")" != "$failed" ] || [ "$(age "$fl")" -ge "$repeat" ]; then
              if send "$host: failed systemd units" "Failed on $host: $failed" high rotating_light; then
                printf %s "$failed" > "$fl"; else rc=1; fi
            fi
          elif [ -f "$fl" ]; then
            if send "$host: no failed units any more" "All units on $host are healthy again." default white_check_mark; then
              rm -f "$fl"; else rc=1; fi
          fi
        ''}
        exit $rc
      '';
    in
    {
      options.fleet.alerts = {
        enable = lib.mkEnableOption "disk and failed-unit alerts to ntfy";
        secretFile = lib.mkOption {
          type = lib.types.path;
          description = "sops file with the key ntfy_alert_token (an ntfy access token that may publish to the topic).";
        };
        url = lib.mkOption {
          type = lib.types.str;
          default = "https://ntfy.local.isocloud.xyz";
          description = "Base URL of the ntfy server.";
        };
        topic = lib.mkOption {
          type = lib.types.str;
          default = "homelab-alerts";
          description = "ntfy topic the alerts go to.";
        };
        threshold = lib.mkOption {
          type = lib.types.int;
          default = 85;
          description = "Filesystem usage in percent from which an alert is sent.";
        };
        repeatHours = lib.mkOption {
          type = lib.types.int;
          default = 12;
          description = "Do not repeat the same alert more often than this.";
        };
        memory = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Also alert on low available memory, nearly full swap and OOM kills.";
        };
        memAvailPercent = lib.mkOption {
          type = lib.types.int;
          default = 10;
          description = "Alert when MemAvailable drops below this share of MemTotal (percent).";
        };
        swapPercent = lib.mkOption {
          type = lib.types.int;
          default = 90;
          description = "Alert when swap usage reaches this percentage and available memory is below 2x memAvailPercent.";
        };
        psiPercent = lib.mkOption {
          type = lib.types.int;
          default = 2;
          description = "Alert when memory pressure (PSI 'some', 5 minute average) reaches this percentage. 0 turns the check off.";
        };
        failedUnits = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Also alert on failed systemd units.";
        };
      };

      config = lib.mkIf cfg.enable {
        sops.secrets.ntfy_alert_token.sopsFile = cfg.secretFile;
        environment.systemPackages = [ script ];
        systemd.services.fleet-alerts = {
          description = "Disk and failed-unit alerts to ntfy";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${script}/bin/fleet-alerts";
          };
        };
        systemd.timers.fleet-alerts = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "5min";
            OnUnitActiveSec = "15min";
          };
        };
      };
    };
}
