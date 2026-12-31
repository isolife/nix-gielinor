{
  # fleet.heartbeat: dead-man's switch. A timer pings healthchecks.io every 5 minutes (https://hc-ping.com/<ping key>/<slug>);
  # when the pings stop (host, network or power down) healthchecks.io emails the owner from outside the house. This is the
  # alert path that does not depend on ntfy (which runs on wizardtower). Checks: period 15 min, grace 30 min, so an outage
  # is reported after ~45 min. The ping key (project-wide, one for all checks) is the sops key hc_ping_key in secretFile.
  # Other modules ping their own check through `fleet-hc-ping <slug> [fail|start]` (fleet.backup does).
  # probes.<slug>.url: heartbeat on behalf of a machine that cannot run this module (Home Assistant).
  flake.modules.nixos.heartbeat =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.fleet.heartbeat;
      # ownUrl: the secret is this host's own check URL, and the slug argument is ignored.
      # The else branch is the original two lines, byte for byte, so existing hosts build the same script.
      urlLine =
        if cfg.ownUrl then
          ''url="$(cat ${config.sops.secrets.hc_ping_url.path})''${2:+/$2}"''
        else
          "key=$(cat ${config.sops.secrets.hc_ping_key.path})\n"
          + ''url="https://hc-ping.com/$key/$1''${2:+/$2}"'';
      ping = pkgs.writeShellScriptBin "fleet-hc-ping" ''
        # fleet-hc-ping <slug> [fail|start|<exit code>]: one ping, retried; never fails the caller
        set -u
        ${urlLine}
        ${pkgs.curl}/bin/curl -fsS -m 10 --retry 5 --retry-delay 5 -o /dev/null "$url" || echo "fleet-hc-ping: ping $1 ''${2:-} failed" >&2
        exit 0
      '';
      every5 = boot: {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = boot;
          OnUnitActiveSec = "5min";
        };
      };
    in
    {
      options.fleet.heartbeat = {
        enable = lib.mkEnableOption "healthchecks.io heartbeat (dead-man's switch)";
        secretFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "sops file with hc_ping_key (or hc_ping_url with ownUrl). null = the host's default sops file.";
        };
        ownUrl = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            For internet-facing hosts: the sops secret is hc_ping_url (this host's own check URL, https://hc-ping.com/<uuid>)
            instead of the project-wide hc_ping_key, so a compromised host can fake only its own check. No probes then.
          '';
        };
        slug = lib.mkOption {
          type = lib.types.str;
          default = config.networking.hostName;
          description = "Check slug on healthchecks.io (the check's name, lower-case).";
        };
        probes = lib.mkOption {
          default = { };
          example = {
            homeassistant.url = "http://192.168.68.12:8123/manifest.json";
          };
          description = ''
            Heartbeats on behalf of other machines: every 5 minutes, ping check <name> only if <url> answers 2xx.
            No /fail ping: a short blip (restart) stays silent, only a ~45-minute outage alerts.
          '';
          type = lib.types.attrsOf (
            lib.types.submodule {
              options.url = lib.mkOption { type = lib.types.str; };
            }
          );
        };
      };

      config = lib.mkIf cfg.enable (
        lib.mkMerge [
          {
            assertions = [
              {
                assertion = !(cfg.ownUrl && cfg.probes != { });
                message = "fleet.heartbeat.ownUrl can't run probes: they need the project ping key.";
              }
            ];
            sops.secrets.${if cfg.ownUrl then "hc_ping_url" else "hc_ping_key"} =
              lib.optionalAttrs (cfg.secretFile != null)
                {
                  sopsFile = cfg.secretFile;
                };
            environment.systemPackages = [ ping ];
            systemd.services.fleet-heartbeat = {
              description = "healthchecks.io heartbeat";
              after = [ "network-online.target" ];
              wants = [ "network-online.target" ];
              serviceConfig = {
                Type = "oneshot";
                ExecStart = "${ping}/bin/fleet-hc-ping ${cfg.slug}";
              };
            };
            systemd.timers.fleet-heartbeat = every5 "1min";
          }
          {
            systemd.services = lib.mapAttrs' (
              name: probe:
              lib.nameValuePair "fleet-probe-${name}" {
                description = "healthchecks.io probe for ${name} (${probe.url})";
                after = [ "network-online.target" ];
                wants = [ "network-online.target" ];
                serviceConfig.Type = "oneshot";
                script = ''
                  if ${pkgs.curl}/bin/curl -fsS -m 10 --retry 2 --retry-delay 5 -o /dev/null ${lib.escapeShellArg probe.url}; then
                    ${ping}/bin/fleet-hc-ping ${name}
                  else
                    echo "${name}: ${probe.url} did not answer, no ping sent"
                  fi
                '';
              }
            ) cfg.probes;
            systemd.timers = lib.mapAttrs' (
              name: _: lib.nameValuePair "fleet-probe-${name}" (every5 "2min")
            ) cfg.probes;
          }
        ]
      );
    };
}
