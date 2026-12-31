{
  # Hermes' MCP servers, run on this host instead of asgard.
  #
  # Hermes connects with: ssh -T mcp@<host> <server>      (stdio MCP over SSH, as before)
  #   - the `mcp` user's SSH sessions are forced into fleet-mcp (sshd ForceCommand): no shell, no
  #     tty, no forwarding. The only thing the key can do is start one of the servers listed below.
  #   - fleet-mcp passes the server name to fleet-mcp-run through one sudo rule. fleet-mcp-run
  #     checks the name against a fixed list and runs that server's pinned image.
  #   - each server is a container built from python + one pinned PyPI package (no runtime
  #     downloads), read-only, all capabilities dropped, memory and pid limits.
  #   - credentials come from sops (secrets/<host>.yaml: mcp.<server>.env, dotenv), root-only.
  flake.modules.nixos.mcp =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.fleet.mcp;
      docker = "${config.virtualisation.docker.package}/bin/docker";

      # Bump a package here and the next deploy builds a new image. Bump depsBefore with it, to a date after the package's release.
      # depsBefore pins the dependencies: pip and npm ignore anything published later. Without it a rebuild takes the newest
      # versions, and a newer unifi-core removed a module that unifi-network-mcp 0.26.1 and unifi-protect-mcp 0.7.5 import.
      depsBefore = "2026-12-20T00:00:00Z";
      catalog = {
        nixos = {
          package = "mcp-nixos==3.1.0";
          command = "mcp-nixos";
        };
        proxmox = {
          package = "proxmox-mcp-server==1.4.4";
          command = "proxmox-mcp-server";
          secret = true;
        };
        unifi-network = {
          package = "unifi-network-mcp==0.26.1";
          command = "unifi-network-mcp";
          secret = true;
          environment = {
            UNIFI_PORT = "443";
            UNIFI_SITE = "default";
            UNIFI_VERIFY_SSL = "false";
            UNIFI_TOOL_REGISTRATION_MODE = "lazy";
            # in a container the server defaults to HTTP on :3000; Hermes needs stdio
            UNIFI_MCP_HTTP_ENABLED = "false";
          };
        };
        unifi-protect = {
          package = "unifi-protect-mcp==0.7.5";
          command = "unifi-protect-mcp";
          secret = true;
          environment = {
            UNIFI_PORT = "443";
            UNIFI_VERIFY_SSL = "false";
            UNIFI_TOOL_REGISTRATION_MODE = "lazy";
            # in a container the server defaults to HTTP on :3000; Hermes needs stdio
            UNIFI_MCP_HTTP_ENABLED = "false";
          };
        };
        # Kaneo's own MCP server (npm). The only entry that is not a pip package: it carries its base image, install step, user and entrypoint.
        kaneo = {
          package = "@kaneo/mcp@0.1.14";
          command = "kaneo-mcp";
          base = "docker.io/library/node:22-alpine@sha256:c610fcdfb1d5b4740dd70c284ed3cb16bb857e0f7166196e36a5501df7a3aa32";
          install = "npm install --prefix /app --no-audit --no-fund --before=${depsBefore} @kaneo/mcp@0.1.14";
          user = "node";
          entrypoint = [
            "node"
            "/app/node_modules/@kaneo/mcp/dist/index.js"
            "serve"
          ];
          secret = true;
          environment.KANEO_API_URL = "https://kaneo.local.isocloud.xyz";
        };
      };

      servers = lib.genAttrs cfg.servers (
        n:
        {
          secret = false;
          environment = { };
        }
        // catalog.${n}
      );

      tagOf =
        n: s:
        "fleet-mcp-${n}:${
          builtins.substring 0 12 (
            builtins.hashString "sha256" "${cfg.baseImage}|${depsBefore}|${s.package}|${s.command}${
              lib.optionalString (s ? base) "|${s.base}|${s.install}"
            }"
          )
        }";

      dockerfile =
        s:
        if s ? install then
          ''
            FROM ${s.base}
            RUN ${s.install}
            USER ${s.user}
            ENTRYPOINT ${builtins.toJSON s.entrypoint}
          ''
        else
          ''
            FROM ${cfg.baseImage}
            RUN pip install --no-cache-dir --uploaded-prior-to ${depsBefore} ${lib.escapeShellArg s.package} \
             && useradd --system --uid 10001 --no-create-home mcp
            USER mcp
            ENTRYPOINT ["${s.command}"]
          '';

      runScript = pkgs.writeShellScriptBin "fleet-mcp-run" ''
        set -eu
        case "''${1:-}" in
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (n: s: ''
            ${n})
              exec ${docker} run --rm -i \
                --read-only --tmpfs /tmp:rw,size=64m -e HOME=/tmp \
                --cap-drop ALL --security-opt no-new-privileges \
                --pids-limit 256 --memory 512m \
                ${lib.optionalString s.secret "--env-file ${config.sops.secrets."mcp/${n}.env".path}"} \
                ${
                  lib.concatStringsSep " " (
                    lib.mapAttrsToList (k: v: "-e ${lib.escapeShellArg "${k}=${v}"}") s.environment
                  )
                } \
                ${tagOf n s}
              ;;
          '') servers
        )}
        *)
          echo "unknown MCP server: ''${1:-}" >&2
          exit 2
          ;;
        esac
      '';

      # sshd ForceCommand: the client's command line is only ever a server name
      wrapper = pkgs.writeShellScriptBin "fleet-mcp" ''
        set -euf
        # one word, split without globbing
        set -- ''${SSH_ORIGINAL_COMMAND:-}
        if [ "$#" -ne 1 ]; then
          echo "usage: ssh mcp@host <server>" >&2
          exit 2
        fi
        exec /run/wrappers/bin/sudo -n /run/current-system/sw/bin/fleet-mcp-run "$1"
      '';
    in
    {
      options.fleet.mcp = {
        servers = lib.mkOption {
          type = lib.types.listOf (lib.types.enum (builtins.attrNames catalog));
          default = [ ];
          description = "MCP servers this host runs (from the catalog in modules/server/mcp.nix).";
        };
        authorizedKeys = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "SSH public keys (Hermes) that may start the servers.";
        };
        secretFiles = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Per-server sops file holding mcp.<server>.env, for servers whose credentials are not in secrets/<host>.yaml.";
        };
        baseImage = lib.mkOption {
          type = lib.types.str;
          default = "docker.io/library/python:3.15-slim@sha256:0f67aa500f18586fe4e9bb124c4431661e28e5254fddab76027fc8b8fc751b8a";
          description = "Base image for every pip server image (3.13: unifi-*-mcp need >=3.13). Pinned by digest: these containers hold the Proxmox and UniFi credentials.";
        };
      };

      config = lib.mkIf (cfg.servers != [ ]) {
        assertions = [
          {
            assertion = config.virtualisation.docker.enable;
            message = "fleet.mcp needs the docker feature.";
          }
          {
            assertion = cfg.authorizedKeys != [ ];
            message = "fleet.mcp.authorizedKeys is empty: nothing could start an MCP server.";
          }
        ];

        users.groups.mcp = { };
        users.users.mcp = {
          isSystemUser = true;
          group = "mcp";
          home = "/var/lib/mcp";
          createHome = true;
          shell = pkgs.bashInteractive; # sshd needs a real shell to run the ForceCommand
          openssh.authorizedKeys.keys = cfg.authorizedKeys;
        };

        hardening.extraSshUsers = [ "mcp" ];
        services.openssh.extraConfig = ''
          Match User mcp
            ForceCommand /run/current-system/sw/bin/fleet-mcp
            PermitTTY no
            AllowTcpForwarding no
            AllowAgentForwarding no
            X11Forwarding no
            PermitTunnel no
        '';

        security.sudo.extraRules = [
          {
            users = [ "mcp" ];
            commands = [
              {
                command = "/run/current-system/sw/bin/fleet-mcp-run";
                options = [ "NOPASSWD" ];
              }
            ];
          }
        ];

        environment.systemPackages = [
          wrapper
          runScript
        ];

        sops.secrets = lib.mapAttrs' (
          n: _:
          lib.nameValuePair "mcp/${n}.env" (
            lib.optionalAttrs (cfg.secretFiles ? ${n}) { sopsFile = cfg.secretFiles.${n}; }
          )
        ) (lib.filterAttrs (_: s: s.secret) servers);

        systemd.services = lib.mapAttrs' (
          n: s:
          lib.nameValuePair "mcp-image-${n}" {
            description = "Build the pinned MCP image for ${n}";
            wantedBy = [ "multi-user.target" ];
            requires = [ "docker.service" ];
            after = [
              "docker.service"
              "network-online.target"
            ];
            wants = [ "network-online.target" ];
            path = [ config.virtualisation.docker.package ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              TimeoutStartSec = "20min";
            };
            script = ''
              if ! docker image inspect ${tagOf n s} >/dev/null 2>&1; then
                docker build --pull --tag ${tagOf n s} - <<'DOCKERFILE'
              ${dockerfile s}
              DOCKERFILE
              fi
            '';
          }
        ) servers;
      };
    };
}
