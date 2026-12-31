{ config, lib, ... }:

let
  inherit (config.flake) darwinConfigurations;
in
{
  perSystem =
    { pkgs, ... }:
    {
      # Evaluates every Mac without building it, so a change made on ops can't silently break one
      checks.darwin-evaluates = pkgs.writeText "darwin-evaluates" (
        lib.concatLines (
          lib.mapAttrsToList (
            name: mac: "${name} ${builtins.unsafeDiscardStringContext mac.config.system.build.toplevel.drvPath}"
          ) darwinConfigurations
        )
      );

      # Docker publishes ports by writing its own iptables rules, which bypass the NixOS
      # firewall. So every published port must name its bind address on purpose:
      #   "127.0.0.1:8081:80"  loopback only (the default: Traefik or an SSH tunnel reaches it)
      #   "0.0.0.0:443:443"    exposed on every interface, on purpose
      #   "8081:80"            FAILS: Docker would bind it to every interface silently
      checks.stacks-explicit-bind =
        pkgs.runCommand "stacks-explicit-bind" { nativeBuildInputs = [ pkgs.yq-go ]; }
          ''
            status=0
            for f in ${../../stacks}/*/compose.yaml; do
              [ -e "$f" ] || continue
              bad=$(yq -r '
                .services[]?.ports[]? |
                select(
                  (tag == "!!str" and test("^[0-9]+(-[0-9]+)?:"))
                  or (tag == "!!map" and has("published") and (has("host_ip") | not))
                )' "$f")
              if [ -n "$bad" ]; then
                echo "$f publishes a port without a bind address:" >&2
                echo "$bad" >&2
                status=1
              fi
            done
            [ "$status" = 0 ] && touch $out
            exit $status
          '';

      # The Docker socket is root on the host. Only the socket-proxy service may mount it; anything
      # else (Traefik, dashboards) talks to the proxy, which allows read-only API calls.
      checks.stacks-docker-socket =
        pkgs.runCommand "stacks-docker-socket" { nativeBuildInputs = [ pkgs.yq-go ]; }
          ''
            status=0
            for f in ${../../stacks}/*/compose.yaml; do
              [ -e "$f" ] || continue
              bad=$(yq -r '
                .services | to_entries[] |
                select(.key != "socket-proxy") |
                select((.value.volumes // []) | map(tostring | test("docker\\.sock")) | any) |
                .key' "$f")
              if [ -n "$bad" ]; then
                echo "$f: these services mount the Docker socket (use the socket-proxy service):" >&2
                echo "$bad" >&2
                status=1
              fi
            done
            [ "$status" = 0 ] && touch $out
            exit $status
          '';
    };
}
