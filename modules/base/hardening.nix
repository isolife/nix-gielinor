{
  # SSH and firewall guardrails. The assertions fail the build, so a later change cannot
  # quietly undo them. Adapted from the pattern in nix-fleet's hosts/nixos/hardening.nix.
  flake.modules.nixos.hardening =
    { config, lib, ... }:
    let
      cfg = config.hardening;
      name = config.host.name;
      user = config.host.user.name;
      ssh = config.services.openssh.settings;
      fw = config.networking.firewall;
      subset = ports: allowed: lib.all (p: builtins.elem p allowed) ports;
    in
    {
      options.hardening = {
        allowedTCPPorts = lib.mkOption {
          type = lib.types.listOf lib.types.port;
          default = [ 22 ];
          description = ''
            TCP ports the NixOS firewall may open on this host. A new one is a deliberate
            change here. Docker-published ports are NOT covered: they bypass this firewall,
            see modules/flake/checks.nix.
          '';
        };
        containerTCPPorts = lib.mkOption {
          type = lib.types.listOf lib.types.port;
          default = [ ];
          description = ''
            TCP ports on THIS host that containers may reach through the host's own address, on Docker bridges only
            (docker0 and br-*). A container that calls https://<name>.local.isocloud.xyz resolves to this host, so the
            packet lands on the host's INPUT chain, which drops it unless the port is open there. Not reachable from the LAN.
          '';
        };
        extraSshUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Users besides the admin allowed to log in over SSH (key only), e.g. the restricted mcp user.";
        };
        allowedUDPPorts = lib.mkOption {
          type = lib.types.listOf lib.types.port;
          default = [ ];
          description = "UDP ports the NixOS firewall may open on this host.";
        };
      };

      config = {
        networking.firewall.interfaces = lib.mkIf (cfg.containerTCPPorts != [ ]) (
          lib.genAttrs [ "docker0" "br-+" ] (_: {
            allowedTCPPorts = cfg.containerTCPPorts;
          })
        );

        services.openssh = {
          enable = true;
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            PermitRootLogin = "no";
            AllowUsers = [ user ] ++ cfg.extraSshUsers;
            AuthenticationMethods = "publickey";
            X11Forwarding = false;
          };
        };

        assertions = [
          {
            assertion = lib.all (i: subset i.allowedTCPPorts cfg.containerTCPPorts) (
              lib.attrValues fw.interfaces
            );
            message = "${name}: per-interface firewall ports must be listed in hardening.containerTCPPorts.";
          }
          {
            assertion = !ssh.PasswordAuthentication && !ssh.KbdInteractiveAuthentication;
            message = "SSH must stay key-only on ${name}.";
          }
          {
            assertion = ssh.PermitRootLogin == "no";
            message = "SSH root login must stay off on ${name}.";
          }
          {
            assertion =
              ssh.AllowUsers == [ user ] ++ cfg.extraSshUsers && ssh.AuthenticationMethods == "publickey";
            message = "SSH on ${name} must only allow ${user} (and hardening.extraSshUsers), by public key.";
          }
          {
            assertion = config.users.users.${user}.openssh.authorizedKeys.keys != [ ];
            message = "${user} needs at least one SSH key (host.user.authorizedKeys), or nobody can log in.";
          }
          {
            assertion = !(builtins.elem "docker" config.users.users.${user}.extraGroups);
            message = "${user} must not be in the docker group (root without sudo). Use sudo docker.";
          }
          {
            assertion =
              subset fw.allowedTCPPorts cfg.allowedTCPPorts
              && subset fw.allowedUDPPorts cfg.allowedUDPPorts
              && fw.allowedTCPPortRanges == [ ]
              && fw.allowedUDPPortRanges == [ ];
            message = "${name}'s firewall opens more than hardening.allowedTCPPorts/allowedUDPPorts. If that is intended, add the port there.";
          }
        ];
      };
    };
}
