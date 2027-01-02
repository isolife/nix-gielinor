{ config, inputs, ... }:

let
  host = {
    name = "varrock";
    system = "x86_64-linux";
    role = "desktop";
    user = {
      name = "iso";
      fullName = "Iso";
      email = "38397492+isolife@users.noreply.github.com"; # GitHub noreply address
      # sshSigningKey: add this PC's own key to hosts/ssh-keys.nix after the install (homelab/fleet/varrock.md)
      authorizedKeys = [
        config.sshKeys.mac
        config.sshKeys.ops
        config.sshKeys.varrock
      ];
    };
    state.version = "26.11";
  };

  # Made after the install, when the host key exists (homelab/fleet/varrock.md). Until then there is no backup.
  backupSecret = ../../../../secrets/varrock/backup.yaml;
in
{
  # varrock: the owner's desktop PC at home. COSMIC, NVIDIA, games. NixOS has its own encrypted disk; Windows (ETS6) stays on
  # another one. ops deploys it (`just deploy varrock`), or the PC switches itself (`just os-switch`).
  flake.nixosConfigurations.varrock = inputs.nixpkgs.lib.nixosSystem {
    modules = with config.flake.modules.nixos; [
      base
      hardening
      desktop
      cosmic
      nvidia
      stylix
      kitty
      claude
      backup
      varrock
    ];
  };

  flake.modules.nixos.varrock = {
    imports = [
      inputs.disko.nixosModules.disko
      ./_hardware.nix
      ./_disko.nix
      ./_apps.nix
      (import ./_deploy.nix { opsKey = config.sshKeys.ops; })
    ];

    inherit host;

    hardening.allowedTCPPorts = [
      22
      53317 # LocalSend
    ];
    hardening.allowedUDPPorts = [
      5353 # mDNS (Avahi, on with COSMIC): finds printers and other devices
      53317 # LocalSend
    ];

    # `ssh ops`: the jump host, which reaches the other servers by name
    programs.ssh.extraConfig = ''
      Host ops
        HostName 192.168.68.21
        User iso
    '';
    programs.ssh.knownHosts."192.168.68.21".publicKey =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILC5K9G9itqQr7TsL3a5ptqnb2e7NRRMbthyuo3ag+jL";

    sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    fleet.backup = {
      enable = builtins.pathExists backupSecret;
      repository = "rclone:OD-Private:Homelab-backup/restic-varrock";
      secretFile = backupSecret;
      paths = [ "/home" ];
      # The PC is usually off at 04:30; the timer is persistent, so a missed run starts after the next boot.
      # Left out: caches, the bin, and games (downloaded again)
      exclude = [
        "/home/*/.cache"
        "/home/*/.local/share/Trash"
        "/home/*/.local/share/Steam"
        "/home/*/Games"
      ];
    };

    home-manager.users.${host.user.name}.imports = with config.flake.modules.homeManager; [
      zsh
      ohMyPosh
      ssh
      git
      gh
      nh
      nixIndex
      direnv
      cli
    ];
  };
}
