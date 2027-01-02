{
  config,
  inputs,
  ...
}:

let
  host = {
    name = "ops";
    system = "x86_64-linux";
    role = "server";
    user = {
      name = "iso";
      authorizedKeys = [
        # The Mac's ~/.ssh/id_ed25519.pub
        config.sshKeys.mac
        # The desktop PC
        config.sshKeys.varrock
        # Hermes (LXC 108): this host is Hermes' jump host, its ssh alias lands here
        config.sshKeys.hermes
      ];
    };
    state.version = "26.05";
  };
in
{
  # ops: the operator box that replaces asgard's non-Docker roles (homelab/fleet/archive/wave-5.md): jump host for Hermes, native Nix builder and
  # deployer for the fleet (wizardtower, fairyring), checkouts of fleet / homelab, gh, rclone.
  # It runs no containers and no public service: no published ports, no Pangolin target, firewall = ssh only.
  # Proxmox VM110, UEFI (OVMF), one virtio-scsi disk, 192.168.68.21 (.20 is the MacBook Air fixed-IP reservation).
  flake.nixosConfigurations.ops = inputs.nixpkgs.lib.nixosSystem {
    modules = with config.flake.modules.nixos; [
      base
      hardening
      alerts
      heartbeat
      ops
    ];
  };

  flake.modules.nixos.ops =
    { config, pkgs, ... }:
    {
      imports = [
        inputs.disko.nixosModules.disko
        ./_hardware.nix
        ./_disko.nix
        ./_fairyring-backup.nix
      ];

      inherit host;

      fleet.alerts = {
        enable = true;
        secretFile = ../../../../secrets/ops/ntfy-alerts.yaml;
      };

      # Dead-man's switch: healthchecks.io check "ops" (modules/server/heartbeat.nix).
      fleet.heartbeat = {
        enable = true;
        secretFile = ../../../../secrets/ops/healthchecks.yaml;
        # Home Assistant (VM101) cannot run this module: ops pings check "homeassistant" while HA's web server answers.
        probes.homeassistant.url = "http://192.168.68.12:8123/manifest.json";
      };

      networking.useDHCP = false;
      networking.useNetworkd = true;
      services.resolved.enable = true;
      systemd.network.networks."10-lan" = {
        matchConfig.Name = "en*";
        address = [ "192.168.68.21/24" ];
        routes = [ { Gateway = "192.168.68.1"; } ];
        dns = [
          "192.168.68.16"
          "192.168.68.1"
        ];
        linkConfig.RequiredForOnline = "routable";
      };

      # What an operator box needs. Builds of fairyring and loki happen here (3 GB RAM + zram swap is enough to evaluate them;
      # fairyring itself has 1 GB and cannot).
      # GitHub CLI login without `gh auth login`: the token is a sops secret (secrets/ops/gh.yaml, decrypted at boot with this host's
      # ssh key, readable by iso only) and `gh` is wrapped to export it as GH_TOKEN on every run, so it also works in scripts and over
      # `ssh ops gh ...`. git push keeps using the per-repo deploy keys below. Token = fine-grained `ops-gh`: only nix-gielinor, homelab and
      # the two archived config repos; contents, pull requests, issues and actions read/write. It cannot manage keys or see other repos. Expires after 1 year.
      sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
      sops.secrets.gh_token = {
        sopsFile = ../../../../secrets/ops/gh.yaml;
        owner = "iso";
        mode = "0400";
      };
      # Pangolin integration API key (org-scoped, made in the dashboard). The API listens on fairyring's loopback only;
      # use it through an ssh tunnel: ssh -fN -L 127.0.0.1:13003:127.0.0.1:3003 fairyring, then http://127.0.0.1:13003/v1/.
      sops.secrets.pangolin_api_key = {
        sopsFile = ../../../../secrets/ops/pangolin.yaml;
        owner = "iso";
        mode = "0400";
      };

      environment.systemPackages = with pkgs; [
        (writeShellScriptBin "gh" ''
          export GH_TOKEN="$(cat ${config.sops.secrets.gh_token.path})"
          exec ${pkgs.gh}/bin/gh "$@"
        '')
        rclone
        sops
        age
        ssh-to-age
        zstd
        dnsutils
        python3
        yq-go
        nixfmt
        deadnix
        openssl
      ];

      # The inventory Hermes and the scripts rely on, by name. New host keys are accepted on first use and refused if they change.
      programs.ssh.extraConfig = ''
        Host *
          StrictHostKeyChecking accept-new
        # One read/write deploy key per GitHub repo (GitHub allows a key on only one repo). Keys live in ~/.ssh on ops, never in git.
        Host github-nix-gielinor
          HostName github.com
          User git
          IdentityFile ~/.ssh/deploy_nix_gielinor
          IdentitiesOnly yes
        Host github-homelab
          HostName github.com
          User git
          IdentityFile ~/.ssh/deploy_homelab
          IdentitiesOnly yes
        Host proxmox
          HostName 192.168.68.10
          User root
        Host z2m
          HostName 192.168.68.11
          User root
        Host mqtt
          HostName 192.168.68.14
          User root
        Host adguard
          HostName 192.168.68.16
          User root
        Host homeassistant
          HostName 192.168.68.12
          User iso
        Host loki nixos
          HostName 192.168.68.15
          User iso
        # bifrost: the VPS's name before 2026-12-22, kept as an alias until nothing uses it
        Host fairyring bifrost
          HostName 172.245.178.249
          User iso
        Host wizardtower tower
          HostName 192.168.68.18
          User iso
        Host asgard
          HostName 192.168.68.19
          User iso
        Host hermes hermesagent
          HostName 192.168.68.17
          User hermes
        # The desktop PC: off when not in use. Windows has the same address
        Host varrock
          HostName 192.168.68.24
          User iso
        # One shared connection per alias: a deploy opens many, which set off UniFi's EMERGING_SCAN alerts. %n (the alias), not %C:
        # both GitHub aliases are git@github.com and would share a socket, so the wrong deploy key. Tunnels (ssh -N) keep their own
        # connection, or they would die with the shared one. A shared connection hides a lockout: after an ssh or firewall change on
        # fairyring, test with `ssh -o ControlPath=none fairyring true`.
        Match localuser iso originalhost fairyring,bifrost,github-nix-gielinor,github-homelab !sessiontype none
          ControlMaster auto
          ControlPath /run/ssh-iso/%r@%n:%p
          ControlPersist 10m
          ServerAliveInterval 15
          ServerAliveCountMax 3
      '';
      # The sockets; ssh fails if the directory is missing
      systemd.tmpfiles.rules = [ "d /run/ssh-iso 0700 iso users -" ];
    };
}
