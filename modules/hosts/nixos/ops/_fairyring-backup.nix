# Nightly pull of fairyring's Pangolin state (database, config, server key, certificates) to ops.
# ops pulls, so fairyring holds no backup credentials and cannot reach the copies. Off-site comes for free: ops is in the
# 03:30 vzdump, which pve-offsite sends to restic on OneDrive. A failed run fails the unit, and fleet.alerts reports it.
# Restore: unpack the tarball; db.sqlite at its top level replaces pangolin/config/db/db.sqlite (stack stopped).
{ config, pkgs, ... }:
let
  pull = pkgs.writeShellApplication {
    name = "fairyring-backup";
    # ssh comes from the unit's path, not from here
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gnutar
      gzip
      sqlite
    ];
    text = ''
      dest=''${DEST:-$HOME/backups/fairyring/nightly}
      umask 077
      mkdir -p "$dest"
      work=$(mktemp -d "$dest/.work.XXXXXX")
      trap 'rm -rf -- "$work"' EXIT

      # sqlite's .backup gives a consistent copy of the live database; the live file itself is left out of the tar.
      ssh -o BatchMode=yes fairyring sudo bash -s >"$work/state.tgz" <<'REMOTE'
      set -euo pipefail
      t=$(mktemp -d)
      trap 'rm -rf -- "$t"' EXIT
      sqlite3 -readonly /var/lib/stacks/pangolin/config/db/db.sqlite ".timeout 10000" ".backup $t/db.sqlite"
      rc=0
      tar -cz --exclude='pangolin/config/db/db.sqlite*' --exclude='pangolin/config/traefik/logs' \
        -C /var/lib/stacks pangolin -C "$t" db.sqlite || rc=$?
      # 1 = a file changed while being read
      [ "$rc" -le 1 ]
      REMOTE

      tar -xzf "$work/state.tgz" -C "$work" db.sqlite
      [ "$(sqlite3 "$work/db.sqlite" 'PRAGMA integrity_check;')" = ok ]
      mv "$work/state.tgz" "$dest/pangolin-$(date +%Y%m%d-%H%M%S).tgz"
      # keep the newest 14
      find "$dest" -maxdepth 1 -name 'pangolin-*.tgz' | sort -r | tail -n +15 | xargs -r rm --
    '';
  };
in
{
  systemd.services.fairyring-backup = {
    description = "Pull fairyring's Pangolin state";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ config.programs.ssh.package ];
    serviceConfig = {
      Type = "oneshot";
      User = "iso";
      ExecStart = "${pull}/bin/fairyring-backup";
    };
  };
  systemd.timers.fairyring-backup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # before the 03:30 vzdump
      OnCalendar = "*-*-* 03:00:00";
      Persistent = true;
    };
  };
}
