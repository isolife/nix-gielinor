{
  config,
  pkgs,
  ...
}:

let
  stack = config.fleet.stacks.pangolin;
  dir = "${stack.dataDir}/config/geoip";
  db = "${dir}/dbip-country.mmdb";
  # Fallback for the first start (or a box that has never downloaded one): the snapshot the module was written against.
  # IP to Country Lite by DB-IP (https://db-ip.com), CC BY 4.0.
  snapshot = pkgs.fetchurl {
    url = "https://download.db-ip.com/free/dbip-country-lite-2026-12.mmdb.gz";
    hash = "sha256-N322vqdimQTqzkv8hCkdG/kAi8BccaGySvL/o3sQxSE=";
  };
  # A file counts as good only if a known Norwegian address (Sikt, 158.36.0.1) resolves to NO: Pangolin's Drop rule
  # ("country is not NO") would otherwise lock everyone out.
  check = pkgs.writeShellScript "geoip-check" ''
    [ "$(${pkgs.libmaxminddb}/bin/mmdblookup --file "$1" --ip 158.36.0.1 country iso_code 2>/dev/null \
      | ${pkgs.gnugrep}/bin/grep -o '"[A-Z][A-Z]"')" = '"NO"' ]
  '';
  refresh = pkgs.writeShellScript "pangolin-geoip-refresh" ''
    set -uo pipefail
    export PATH=${
      pkgs.lib.makeBinPath [
        pkgs.coreutils
        pkgs.curl
        pkgs.gzip
      ]
    }
    install -d -m 0750 ${dir}
    tmp=$(mktemp -p ${dir} .dl.XXXXXX)
    trap 'rm -f "$tmp"' EXIT
    # This month's file appears early in the month; until then last month's is the newest
    for m in "$(date -u +%Y-%m)" "$(date -u -d "$(date -u +%Y-%m-01) -1 month" +%Y-%m)"; do
      if curl -fsSL --retry 3 -m 120 "https://download.db-ip.com/free/dbip-country-lite-$m.mmdb.gz" | gunzip > "$tmp" \
        && ${check} "$tmp"; then
        if [ -s ${db} ] && cmp -s "$tmp" ${db}; then echo "GeoIP $m: unchanged"; exit 0; fi
        chmod 0644 "$tmp"; mv "$tmp" ${db}
        echo "GeoIP $m: installed; restarting Pangolin so it loads it"
        ${pkgs.docker}/bin/docker restart pangolin-pangolin-1 >/dev/null || true
        exit 0
      fi
    done
    echo "GeoIP refresh failed; keeping the current file" >&2
    exit 1
  '';
in
{
  # Country data for Pangolin's access rules (server.maxmind_db_path in _pangolin.nix). Pangolin reads it at start.
  # The rules themselves live in Pangolin (scripts/pangolin-resources.sh); the nftables geoblock stays the first layer.
  systemd.services.stack-pangolin.preStart = ''
    install -d -m 0750 ${dir}
    if ! ${check} ${db}; then
      ${pkgs.gzip}/bin/gunzip -c ${snapshot} > ${db}.new && chmod 0644 ${db}.new && mv ${db}.new ${db}
      echo "GeoIP: installed the snapshot from the Nix store"
    fi
  '';

  systemd.services.pangolin-geoip-refresh = {
    description = "Fetch DB-IP's country database for Pangolin";
    after = [
      "network-online.target"
      "stack-pangolin.service"
    ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = refresh;
    };
  };
  systemd.timers.pangolin-geoip-refresh = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # Monthly, at night (a new file means a ~20 s Pangolin restart)
      OnCalendar = "*-*-05 04:30";
      RandomizedDelaySec = "30m";
      Persistent = true;
    };
  };
}
