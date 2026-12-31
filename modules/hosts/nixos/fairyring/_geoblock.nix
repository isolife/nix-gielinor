{ pkgs, ... }:

let
  state = "/var/lib/geoblock";
  fetch = pkgs.writers.writePython3 "geoblock-norway" {
    flakeIgnore = [ "E501" ]; # the docstring's lines
  } (builtins.readFile ./geoblock-norway.py);
  # One nft transaction, so a reload never leaves the set half-filled
  load = pkgs.writeShellScript "geoblock-load" ''
    set -euo pipefail
    list=${state}/no-ipv4.txt
    [ -s "$list" ] || list=${./no-ipv4.txt}
    {
      echo "flush set inet geoblock no4"
      echo "add element inet geoblock no4 { $(${pkgs.coreutils}/bin/paste -sd, "$list") }"
    } | ${pkgs.nftables}/bin/nft -f -
    echo "Loaded $(${pkgs.coreutils}/bin/wc -l < "$list") Norwegian ranges from $list"
  '';
in
{
  # Only Norwegian IPv4 addresses reach ssh and the websites (TCP 22, 80, 443); this is the only country filter
  # (Traefik's geoblock plugin was dropped in the rewrite). WireGuard (UDP 51820/21820) stays open: Pangolin's tunnels
  # authenticate on their own. The check runs in prerouting, before Docker's DNAT, so it also covers the ports gerbil
  # publishes, which the NixOS input firewall never sees. It fails closed: an empty set drops 22/80/443 for everyone.
  #
  # The list is RIPE NCC's registry data (geoblock-norway.py), refreshed daily. At boot it's the last download, or the
  # snapshot in git (no-ipv4.txt) before the first one. Locked out (abroad)? RackNerd's VNC console, log in as iso.
  networking.nftables.enable = true;
  networking.nftables.tables.geoblock = {
    family = "inet";
    content = ''
      set no4 {
        type ipv4_addr
        flags interval
        auto-merge
      }

      # mangle: after conntrack (so open connections survive a reload), before Docker's DNAT
      chain prerouting {
        type filter hook prerouting priority mangle; policy accept;
        iifname "lo" accept
        ct state established,related accept
        ip saddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } accept
        ip saddr @no4 accept
        tcp dport { 22, 80, 443 } drop
      }
    '';
  };

  # Reloading nftables recreates the table with an empty set, so refill it each time
  systemd.services.geoblock-load = {
    description = "Load Norway's IPv4 ranges into the geoblock set";
    after = [ "nftables.service" ];
    partOf = [ "nftables.service" ];
    wantedBy = [
      "nftables.service"
      "multi-user.target"
    ];
    unitConfig.ReloadPropagatedFrom = [ "nftables.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = load;
      ExecReload = load;
    };
  };

  systemd.services.geoblock-refresh = {
    description = "Fetch Norway's IPv4 ranges from RIPE NCC";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "geoblock";
      ExecStart = [
        "${fetch} ${state}/no-ipv4.txt"
        load
      ];
    };
  };
  systemd.timers.geoblock-refresh = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      RandomizedDelaySec = "1h";
      Persistent = true;
    };
  };
}
