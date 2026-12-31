{
  flake.modules.nixos.docker =
    {
      config,
      lib,
      ...
    }:
    {
      options.fleet.docker.networks = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "traefik" ];
        description = ''
          Docker networks that several stacks share. They are created before any stack starts;
          compose files reference them with `external: true`.
        '';
      };

      config = {
        virtualisation.docker = {
          enable = true;
          daemon.settings = {
            # Docker's default pools are 172.17-31.0.0/16 and then 192.168.0.0/16 in /20 blocks. A
            # busy host runs out of the first and starts handing out 192.168.64.0/20, which covers
            # the Trusted VLAN (192.168.68.0/24). Auto-allocated networks stay inside 172.16.0.0/13
            # in /24s (2048 of them). Stacks that pin a subnet (the arr stack's 172.39.0.0/24) pick
            # it outside that range, so the two can never collide.
            default-address-pools = [
              {
                base = "172.16.0.0/13";
                size = 24;
              }
            ];
            log-driver = "json-file";
            log-opts = {
              max-size = "10m";
              max-file = "3";
            };
          };
        };

        systemd.services.docker-networks = {
          description = "Docker networks shared between stacks";
          wantedBy = [ "multi-user.target" ];
          requires = [ "docker.service" ];
          after = [ "docker.service" ];
          path = [ config.virtualisation.docker.package ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          # An empty script leaves the unit without ExecStart, which systemd rejects, and then no stack starts
          # (found on fairyring, which shares no networks). The non-empty case is unchanged.
          script =
            if config.fleet.docker.networks == [ ] then
              "true"
            else
              lib.concatMapStringsSep "\n" (
                n: "docker network inspect ${n} >/dev/null 2>&1 || docker network create ${n}"
              ) config.fleet.docker.networks;
        };
      };
    };
}
