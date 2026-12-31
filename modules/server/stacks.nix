{
  # fleet.stacks.<name> = { }  runs stacks/<name>/compose.yaml as the systemd unit stack-<name>.service.
  #
  # - The compose directory goes into the Nix store and is linked at /etc/stacks/<name>, so a deploy
  #   ships host and services together and the unit text does not change when only compose does.
  # - `systemctl reload stack-<name>` is `compose up -d`: only services whose definition changed are
  #   recreated. A deploy does that automatically (reloadTriggers on the compose directory).
  # - restartIfChanged = false: bumping docker-compose in nixpkgs must not take every stack down.
  #   A changed unit takes effect at the next reload or boot; a changed compose dir reloads.
  # - Persistent data goes under $STACK_DATA (default /var/lib/stacks/<name>); compose files must not
  #   write to their own directory, which is read-only in the store.
  # - environment = { DOMAIN = "..."; } sets plain (non-secret) variables for ${VAR} interpolation in compose.
  # - envFile = true expects a dotenv under stacks.<name>.env in secretsFile (default: the host's secrets/<host>.yaml);
  #   it reaches compose as --env-file, for ${VAR} interpolation.
  flake.modules.nixos.stacks =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      enabled = lib.filterAttrs (_: s: s.enable) config.fleet.stacks;
      compose = "${pkgs.docker-compose}/bin/docker-compose";

      secretName = name: "stacks/${name}/env";

      # waitForUrl <max seconds> <url>: returns when the URL answers 2xx/3xx, or after the limit. Always exits 0, so a
      # dependency that stays down delays the stack but never keeps it from starting.
      waitForUrl = pkgs.writeShellScript "wait-for-url" ''
        limit=$1 url=$2
        until ${pkgs.curl}/bin/curl --fail --silent --output /dev/null --max-time 5 "$url"; do
          if [ "$SECONDS" -ge "$limit" ]; then
            echo "$url did not answer within $limit s, starting anyway"
            exit 0
          fi
          sleep 3
        done
        echo "$url answered after $SECONDS s"
      '';

      mkUnit =
        name: s:
        let
          envArgs = lib.optionalString s.envFile "--env-file ${config.sops.secrets.${secretName name}.path}";
          cmd = "${compose} --project-name ${name} --file /etc/stacks/${name}/compose.yaml ${envArgs}";
        in
        {
          description = "Compose stack ${name}";
          wantedBy = lib.optional s.autostart "multi-user.target";
          requires = [
            "docker.service"
            "docker-networks.service"
          ];
          after = [
            "docker.service"
            "docker-networks.service"
            "network-online.target"
          ];
          wants = [ "network-online.target" ];
          unitConfig.RequiresMountsFor = [ s.dataDir ] ++ s.mounts;
          environment = s.environment // {
            STACK_NAME = name;
            STACK_DATA = s.dataDir;
          };
          restartIfChanged = false;
          # reload (= compose up -d, recreates only what changed) when the compose dir OR the stack's variables change;
          # without the second one a DOMAIN or COMPOSE_PROFILES edit stays inactive until someone restarts the unit
          reloadTriggers = [
            s.source
            (builtins.toJSON s.environment)
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            TimeoutStartSec = "15min"; # first start pulls images
            ExecStart = "${cmd} up --detach --remove-orphans";
            ExecReload = "${cmd} up --detach --remove-orphans";
            ExecStop = "${cmd} down";
          }
          // lib.optionalAttrs (s.waitFor != [ ]) {
            ExecStartPre = map (url: "${waitForUrl} 300 ${lib.escapeShellArg url}") s.waitFor;
          };
        };
    in
    {
      options.fleet.stacks = lib.mkOption {
        default = { };
        description = "Compose stacks this host runs, by directory name under stacks/.";
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              options = {
                enable = lib.mkOption {
                  type = lib.types.bool;
                  default = true;
                };
                source = lib.mkOption {
                  type = lib.types.path;
                  default = ../../stacks/${name};
                  description = "Directory holding compose.yaml.";
                };
                dataDir = lib.mkOption {
                  type = lib.types.str;
                  default = "/var/lib/stacks/${name}";
                  description = "Persistent data, exported to compose as $STACK_DATA.";
                };
                autostart = lib.mkOption {
                  type = lib.types.bool;
                  default = true;
                  description = ''
                    Start the unit at boot and on deploy. false = installed but only started by hand (`systemctl start stack-<n>`),
                    for stacks that must never run on two hosts at once (newt before the edge cutover).
                  '';
                };
                mounts = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  example = [ "/data" ];
                  description = ''
                    Extra mount points the stack needs (RequiresMountsFor). Without this a bind mount of a missing path would
                    silently create an empty directory on the root disk and the apps would see an empty library.
                  '';
                };
                waitFor = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  example = [ "https://id.isocloud.xyz/.well-known/openid-configuration" ];
                  description = ''
                    URLs that should answer before the stack starts (up to 5 minutes each, then it starts anyway). For apps that
                    exit when a service in another stack is not up yet, as at boot. Not used on reload.
                  '';
                };
                environment = lib.mkOption {
                  type = lib.types.attrsOf lib.types.str;
                  default = { };
                  description = "Plain variables for \${VAR} interpolation in the compose file. Not for secrets.";
                };
                envFile = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = "Pass the stack's sops dotenv to compose as --env-file.";
                };
                secretsFile = lib.mkOption {
                  type = lib.types.nullOr lib.types.path;
                  default = null;
                  description = ''
                    sops file holding this stack's dotenv (stacks.<name>.env). Default: the host's secrets/<host>.yaml.
                    One file per stack (secrets/<host>/<stack>.yaml) keeps a stack's secrets separate and can be created
                    without decrypting anything else.
                  '';
                };
              };
            }
          )
        );
      };

      config = {
        assertions = [
          {
            assertion = enabled == { } || config.virtualisation.docker.enable;
            message = "fleet.stacks needs the docker feature (virtualisation.docker.enable).";
          }
        ];

        environment.etc = lib.mapAttrs' (
          n: s: lib.nameValuePair "stacks/${n}" { source = s.source; }
        ) enabled;

        systemd.services = lib.mapAttrs' (n: s: lib.nameValuePair "stack-${n}" (mkUnit n s)) enabled;

        systemd.tmpfiles.rules = lib.mapAttrsToList (_: s: "d ${s.dataDir} 0750 root root -") enabled;

        sops.secrets = lib.mapAttrs' (
          n: s:
          lib.nameValuePair (secretName n) (
            (lib.optionalAttrs s.autostart { restartUnits = [ "stack-${n}.service" ]; })
            // lib.optionalAttrs (s.secretsFile != null) { sopsFile = s.secretsFile; }
          )
        ) (lib.filterAttrs (_: s: s.envFile) enabled);
      };
    };
}
