{
  # fleet.jobs.<name> = { onCalendar; stack ? name; service ? name; environment ? { }; }
  # runs `docker compose run --rm <service>` of an installed stack on a schedule (systemd timer, Persistent). The stack itself
  # is declared in fleet.stacks with autostart = false, so it has its compose file, its secrets and its data dir but no
  # long-running unit. A failed run fails the unit (`systemctl --failed`).
  flake.modules.nixos.jobs =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.fleet.jobs;
      compose = "${pkgs.docker-compose}/bin/docker-compose";
    in
    {
      options.fleet.jobs = lib.mkOption {
        default = { };
        description = "Scheduled one-shot runs of a compose service.";
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              options = {
                onCalendar = lib.mkOption {
                  type = lib.types.str;
                  description = "systemd OnCalendar expression, e.g. \"*-*-* 00:00:00 Europe/Oslo\".";
                };
                stack = lib.mkOption {
                  type = lib.types.str;
                  default = name;
                  description = "The fleet.stacks entry whose compose file is used.";
                };
                service = lib.mkOption {
                  type = lib.types.str;
                  default = name;
                  description = "The compose service to run.";
                };
                environment = lib.mkOption {
                  type = lib.types.attrsOf lib.types.str;
                  default = { };
                  description = "Variables for the run (compose interpolation), e.g. RENOVATE_LIVE.";
                };
              };
            }
          )
        );
      };

      config = lib.mkIf (cfg != { }) {
        systemd.services = lib.mapAttrs' (
          n: j:
          lib.nameValuePair "job-${n}" {
            description = "Scheduled run of ${j.service} (stack ${j.stack})";
            requires = [ "docker.service" ];
            after = [
              "docker.service"
              "docker-networks.service"
              "network-online.target"
            ];
            wants = [ "network-online.target" ];
            environment = j.environment // {
              STACK_NAME = j.stack;
              STACK_DATA = "/var/lib/stacks/${j.stack}";
            };
            serviceConfig = {
              Type = "oneshot";
              TimeoutStartSec = "30min";
              ExecStart = "${compose} --project-name ${j.stack} --file /etc/stacks/${j.stack}/compose.yaml run --rm ${j.service}";
            };
          }
        ) cfg;
        systemd.timers = lib.mapAttrs' (
          n: j:
          lib.nameValuePair "job-${n}" {
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = j.onCalendar;
              Persistent = true;
              RandomizedDelaySec = "2m";
            };
          }
        ) cfg;
      };
    };
}
