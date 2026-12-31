{
  # fleet.backup: nightly restic backup of the irreplaceable data to OneDrive (rclone remote), encrypted, deduplicated, with
  # snapshot history (a deletion or ransomware on the host does not overwrite older snapshots).
  #
  # Secrets (sops, fleet.backup.secretFile): restic_password (the only key to the repository; the owner keeps a copy in 1Password)
  # and rclone_conf (the OneDrive remote). rclone refreshes its OneDrive token by rewriting its config file, so the config is
  # copied once to a writable file in /var/lib/fleet-backup and used from there; delete that file to re-seed it from sops.
  # A failed run fails the unit, and fleet.alerts reports failed units.
  #
  # By hand:  sudo restic-offsite snapshots | sudo restic-offsite ls latest | sudo restic-offsite restore latest --target /tmp/r --include <path>
  flake.modules.nixos.backup =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.fleet.backup;
      state = "/var/lib/fleet-backup";
      rcloneConf = "${state}/rclone.conf";
    in
    {
      options.fleet.backup = {
        enable = lib.mkEnableOption "nightly off-host restic backup";
        repository = lib.mkOption {
          type = lib.types.str;
          example = "rclone:OD-Private:Homelab-backup/restic-wizardtower";
          description = "restic repository.";
        };
        secretFile = lib.mkOption {
          type = lib.types.path;
          description = "sops file with the keys restic_password and rclone_conf.";
        };
        paths = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          description = "Directories to back up.";
        };
        exclude = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "restic --exclude patterns.";
        };
        onCalendar = lib.mkOption {
          type = lib.types.str;
          default = "*-*-* 04:30:00";
          description = "When to run (after the db dumps at 02:45 and the Proxmox backup at 03:30).";
        };
        healthcheckSlug = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "restic-offsite";
          description = "healthchecks.io check to ping after each run (success, or /fail). Needs fleet.heartbeat.";
        };
        pruneOpts = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "--keep-daily 7"
            "--keep-weekly 4"
            "--keep-monthly 6"
          ];
        };
      };

      config = lib.mkIf cfg.enable {
        sops.secrets."backup/restic_password" = {
          sopsFile = cfg.secretFile;
          key = "restic_password";
        };
        sops.secrets."backup/rclone_conf" = {
          sopsFile = cfg.secretFile;
          key = "rclone_conf";
        };
        systemd.tmpfiles.rules = [ "d ${state} 0700 root root -" ];
        # For hand work on the remote: sudo rclone --config ${state}/rclone.conf lsd OD-Private:Homelab-backup
        environment.systemPackages = [ pkgs.rclone ];

        services.restic.backups.offsite = {
          initialize = true;
          inherit (cfg)
            repository
            paths
            exclude
            pruneOpts
            ;
          passwordFile = config.sops.secrets."backup/restic_password".path;
          rcloneConfigFile = rcloneConf;
          backupPrepareCommand = ''
            [ -s ${rcloneConf} ] || install -m 0600 ${
              config.sops.secrets."backup/rclone_conf".path
            } ${rcloneConf}
          '';
          extraBackupArgs = [ "--exclude-caches" ];
          runCheck = true; # structure check after every run (no --read-data); restore drills are done by hand
          createWrapper = true; # restic-offsite: the restic CLI preset to this repository
          timerConfig = {
            OnCalendar = cfg.onCalendar;
            Persistent = true;
            RandomizedDelaySec = "10m";
          };
        };
        systemd.services.restic-backups-offsite.serviceConfig = {
          Nice = 19;
          IOSchedulingClass = "idle";
          MemoryHigh = "1G";
          # SERVICE_RESULT is set by systemd for ExecStopPost: "success" only if backup, forget/prune and check all passed
          ExecStopPost = lib.mkIf (cfg.healthcheckSlug != null) [
            "/bin/sh -c 'if [ \"$SERVICE_RESULT\" = success ]; then /run/current-system/sw/bin/fleet-hc-ping ${cfg.healthcheckSlug}; else /run/current-system/sw/bin/fleet-hc-ping ${cfg.healthcheckSlug} fail; fi'"
          ];
        };
        assertions = [
          {
            assertion = cfg.healthcheckSlug == null || config.fleet.heartbeat.enable;
            message = "fleet.backup.healthcheckSlug needs fleet.heartbeat.enable (it provides fleet-hc-ping and the key).";
          }
        ];
      };
    };
}
