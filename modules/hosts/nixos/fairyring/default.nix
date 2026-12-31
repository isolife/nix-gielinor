{
  config,
  inputs,
  ...
}:

let
  host = {
    name = "fairyring";
    system = "x86_64-linux";
    role = "server";
    user = {
      name = "iso";
      # Only these two keys (D19). ssh itself is reachable from Norway only (_geoblock.nix).
      authorizedKeys = [
        # The Mac's ~/.ssh/id_ed25519.pub
        config.sshKeys.mac
        # ops (VM110): builder and deployer
        config.sshKeys.ops
      ];
    };
    # The box was installed as bifrost on 26.05; stateVersion never changes after install.
    state.version = "26.05";
  };
in
{
  # fairyring: the internet-facing VPS (RackNerd KVM, 1 vCPU, 961 MiB RAM, 20 GB disk, static IPv4, no IPv6).
  # Formerly bifrost in isolife/nix-fleet; rewritten here in place (DECISIONS.md D19, homelab/fleet/fairyring.md).
  #   - Pangolin + Gerbil + Traefik run as the compose stack stacks/pangolin (_pangolin.nix wires secrets and config).
  #   - TCP 22/80/443 answer Norwegian IPv4 only (_geoblock.nix); WireGuard UDP 51820/21820 is open to all.
  #   - sudo needs no password (fleet default, accepted in D19); the console (RackNerd VNC) still needs iso's password.
  #   - 1 GB RAM can't evaluate NixOS: ops builds, copies and activates (homelab/fleet/fairyring.md "Deploy").
  flake.nixosConfigurations.fairyring = inputs.nixpkgs.lib.nixosSystem {
    modules = with config.flake.modules.nixos; [
      base
      hardening
      heartbeat
      docker
      stacks
      fairyring
    ];
  };

  flake.modules.nixos.fairyring =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        inputs.disko.nixosModules.disko
        ./_hardware.nix
        ./_disko.nix
        ./_network.nix
        ./_geoblock.nix
        ./_geoip.nix
        ./_pangolin.nix
      ];

      inherit host;

      # ops pulls a nightly copy of the Pangolin database and needs sqlite3 here for a consistent one
      environment.systemPackages = [ pkgs.sqlite ];

      # Console login (VNC) is the way back when ssh is unreachable (abroad, broken network config), so iso keeps a password.
      # It is declarative: a hash in sops, mutableUsers off, so a rebuild can't lose it. sudo does not ask for it (D19).
      sops.secrets.user_password.neededForUsers = true;
      users.mutableUsers = false;
      users.users.${host.user.name}.hashedPasswordFile = config.sops.secrets.user_password.path;

      # Dead-man's switch. Internet-facing, so it holds only its own check's ping URL, not the project ping key:
      # a compromised fairyring can fake its own check, not silence the others.
      fleet.heartbeat = {
        enable = true;
        ownUrl = true;
      };

      # No disk/failed-unit alerts here: fleet.alerts posts to ntfy.local.isocloud.xyz, which only the LAN reaches.
      # The heartbeat (healthchecks.io emails) is the alert path for this host.

      # Small box: keep logs and the store in check
      services.journald.settings.Journal.SystemMaxUse = "200M";
      nix.gc.options = lib.mkForce "--delete-older-than 7d";

      # systemd-resolved answers LLMNR and mDNS on every interface by default; nothing here needs them
      services.resolved = {
        enable = true;
        settings.Resolve = {
          LLMNR = false;
          MulticastDNS = false;
        };
      };

      # Pangolin publishes 80/443 through Docker (gerbil); listed so the guardrail matches what the box serves
      hardening.allowedTCPPorts = [
        22
        80
        443
      ];
      networking.firewall.allowedTCPPorts = [
        80
        443
      ];
      # Gerbil's WireGuard endpoints (newt sites, olm clients): open to all, the tunnels authenticate themselves
      hardening.allowedUDPPorts = [
        51820
        21820
      ];
      networking.firewall.allowedUDPPorts = [
        51820
        21820
      ];
    };
}
