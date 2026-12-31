{
  # fleet.dumps.<name> = { container; user; database; }  dumps a PostgreSQL database every night.
  #
  # Proxmox backs the VM up crash-consistently; a pg_dump is the copy that restores cleanly on any host. One compressed,
  # verified dump per database and day goes to /var/lib/stacks/_dumps (the data disk, so the Proxmox job carries it off the
  # host), the newest `keep` are kept. A failed dump fails the unit (`systemctl --failed`), it never deletes older dumps.
  # Restore into an empty database of the same image: gunzip -c <file> | docker exec -i <container> psql -U <user> -d <db> -v ON_ERROR_STOP=1 -q
  flake.modules.nixos.dumps =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.fleet.dumps;
      dir = "/var/lib/stacks/_dumps";
      docker = "${config.virtualisation.docker.package}/bin/docker";
      script = pkgs.writeShellScript "db-dump" ''
        set -u
        export PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.gzip
            pkgs.findutils
          ]
        }
        stamp=$(date +%Y%m%d-%H%M)
        rc=0
        ${lib.concatStrings (
          lib.mapAttrsToList (name: d: ''
            out=${dir}/${name}-$stamp.sql.gz
            if ${docker} exec ${d.container} pg_dump -U ${d.user} -d ${d.database} ${lib.optionalString d.clean "--clean --if-exists "}--no-owner --no-privileges ${lib.escapeShellArgs d.extraArgs} \
                 | gzip -9 > "$out.tmp" && [ "''${PIPESTATUS[0]}" -eq 0 ] && gzip -t "$out.tmp" && [ "$(stat -c %s "$out.tmp")" -gt 1024 ]; then
              mv "$out.tmp" "$out"
              echo "${name}: $(stat -c %s "$out") bytes"
              ls -1t ${dir}/${name}-*.sql.gz | tail -n +$((${toString d.keep} + 1)) | xargs -r rm -f --
            else
              echo "${name}: DUMP FAILED" >&2
              rm -f "$out.tmp"
              rc=1
            fi
          '') cfg
        )}
        exit $rc
      '';
    in
    {
      options.fleet.dumps = lib.mkOption {
        default = { };
        description = "PostgreSQL databases in containers that get a nightly dump.";
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              container = lib.mkOption {
                type = lib.types.str;
                example = "airtrail-db-1";
                description = "Name of the running postgres container.";
              };
              user = lib.mkOption { type = lib.types.str; };
              database = lib.mkOption { type = lib.types.str; };
              clean = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = "Emit DROP ... IF EXISTS before every object (restore over an existing schema).";
              };
              extraArgs = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                example = [ "--exclude-schema=tiger" ];
                description = ''
                  Extra pg_dump arguments. PostGIS (dawarich): the image creates the postgis extensions itself, so dump with
                  clean = false and exclude the schemas tiger, tiger_data, topology and the extensions postgis, postgis_topology,
                  fuzzystrmatch and postgis_tiger_geocoder, or the restore stops at "already exists".
                '';
              };
              keep = lib.mkOption {
                type = lib.types.ints.positive;
                default = 14;
                description = "How many dumps to keep.";
              };
            };
          }
        );
      };

      config = lib.mkIf (cfg != { }) {
        systemd.tmpfiles.rules = [ "d ${dir} 0700 root root -" ];
        systemd.services.db-dump = {
          description = "Nightly PostgreSQL dumps";
          after = [ "docker.service" ];
          requires = [ "docker.service" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = script;
          };
        };
        systemd.timers.db-dump = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*-*-* 02:45:00"; # an hour before the Proxmox backup
            Persistent = true;
            RandomizedDelaySec = "5m";
          };
        };
      };
    };
}
