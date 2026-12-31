{
  config,
  inputs,
  lib,
  ...
}:

let
  host = {
    name = "wizardtower";
    system = "x86_64-linux";
    role = "server";
    user = {
      name = "iso";
      authorizedKeys = [
        # The Mac's ~/.ssh/id_ed25519.pub
        config.sshKeys.mac
        # ops (VM110): jump host, builder and deployer that replaces asgard (wave 5)
        config.sshKeys.ops
      ];
    };
    state.version = "26.05";
  };
  # Names under this domain point at wizardtower (AdGuard rewrite *.tower.local.isocloud.xyz ->
  # 192.168.68.18). At cutover from asgard, change it to local.isocloud.xyz.
  domain = "tower.local.isocloud.xyz";

  # secrets/wizardtower.yaml comes from `just bootstrap` after the first install. Stacks that
  # need a secret stay off until it exists (and is `git add`ed).
  hasSecrets = builtins.pathExists ../../../../secrets/wizardtower.yaml;
in
{
  # wizardtower: the NixOS Docker host. Proxmox VM, UEFI (OVMF), one virtio-scsi disk.
  flake.nixosConfigurations.wizardtower = inputs.nixpkgs.lib.nixosSystem {
    modules = with config.flake.modules.nixos; [
      base
      hardening
      docker
      stacks
      dumps
      jobs
      alerts
      backup
      heartbeat
      mcp
      wizardtower
    ];
  };

  flake.modules.nixos.wizardtower = {
    imports = [
      inputs.disko.nixosModules.disko
      ./_hardware.nix
      ./_disko.nix
    ];

    inherit host;

    # What this host runs. One line per stack; the compose file is stacks/<name>/compose.yaml.
    fleet.docker.networks = [ "traefik" ];

    # Hermes' MCP servers (see modules/server/mcp.nix). The key is Hermes' own public key; it can only
    # start these servers: `ssh -T mcp@192.168.68.18 <server>`. The ones with credentials wait for secrets.
    fleet.mcp = {
      authorizedKeys = [
        config.sshKeys.hermes
      ];
      servers = [
        "nixos"
      ]
      ++ lib.optionals hasSecrets [
        "proxmox"
        "unifi-network"
        "unifi-protect"
        "kaneo"
      ];
      # credentials of the two servers that moved from asgard on 2026-12-20 (secrets/wizardtower.yaml could not be re-encrypted without the operator key)
      secretFiles = {
        unifi-protect = ../../../../secrets/wizardtower/mcp-extra.yaml;
        kaneo = ../../../../secrets/wizardtower/mcp-extra.yaml;
      };
    };

    # Nightly pg_dump (modules/server/dumps.nix). Add a line when a database stack arrives.
    fleet.dumps.airtrail = {
      container = "airtrail-db-1";
      user = "airtrail";
      database = "airtrail";
    };
    fleet.dumps.paperless = {
      container = "paperless-db-1";
      user = "paperless";
      database = "paperless";
    };
    # Pocket ID runs as 65532 (distroless nonroot) with a read-only root: its bind-mounted dirs must be that user's
    systemd.tmpfiles.rules = [
      "d /var/lib/stacks/pocket-id/data 0700 65532 65532 -"
      "d /var/lib/stacks/pocket-id/cache 0700 65532 65532 -"
      # OpenKNX runs as uid 1000 (node) without CHOWN
      "d /var/lib/stacks/openknx/data 0700 1000 1000 -"
    ];

    # The 2 TB media disk (ZFS mirror zvol, moved from asgard 2026-12-19). Not in the Proxmox backup (backup=0 on the VM disk).
    fileSystems."/data" = {
      device = "/dev/disk/by-uuid/b0e6ecc5-ff0a-49bc-a5b3-a689ead09c1d";
      fsType = "ext4";
      options = [
        "noatime"
        "nofail"
        "x-systemd.device-timeout=10s"
      ];
    };
    # Disk and failed-unit alerts to ntfy (modules/server/alerts.nix).
    fleet.alerts = {
      enable = true;
      secretFile = ../../../../secrets/wizardtower/ntfy-alerts.yaml;
    };

    # Nightly off-host backup to OneDrive (modules/server/backup.nix). Irreplaceable data only: media and downloads
    # are left out on purpose (the owner, 2026-12-20). Raw Postgres directories are excluded because the
    # nightly dumps in /var/lib/stacks/_dumps are the restorable copy.
    fleet.backup = {
      enable = true;
      repository = "rclone:OD-Private:Homelab-backup/restic-wizardtower";
      secretFile = ../../../../secrets/wizardtower/backup.yaml;
      healthcheckSlug = "restic-offsite";
      paths = [
        "/var/lib/stacks"
        "/data/obsidian"
        "/data/backups"
        "/data/jellyfin/config"
      ];
      exclude = [
        "*.rehearsal"
        "/var/lib/stacks/paperless/pgdata"
        "/var/lib/stacks/dawarich/pgdata"
        "/var/lib/stacks/airtrail/db"
        "/var/lib/stacks/kaneo/postgres"
        "/var/lib/stacks/jellystat/postgres"
        "/var/lib/stacks/arr/*/MediaCover"
        "/var/lib/stacks/arr/*/logs"
        "/var/lib/stacks/navidrome/data/cache"
        "/var/lib/stacks/backrest/cache"
        "/var/lib/stacks/backrest/restore"
      ];
    };

    # Dead-man's switch: healthchecks.io check "wizardtower" (modules/server/heartbeat.nix).
    fleet.heartbeat = {
      enable = true;
      secretFile = ../../../../secrets/wizardtower/healthchecks.yaml;
    };

    # Scheduled one-shot compose runs (modules/server/jobs.nix).
    fleet.jobs.renovate = {
      onCalendar = "*-*-* 00:00:00 Europe/Oslo";
      environment.RENOVATE_LIVE = "1";
    };
    fleet.dumps.kaneo = {
      container = "kaneo-postgres-1";
      user = "kaneo";
      database = "kaneo";
    };
    fleet.dumps.jellystat = {
      container = "jellystat-db-1";
      user = "postgres";
      database = "jfstat";
    };
    fleet.dumps.dawarich = {
      container = "dawarich-dawarich_db-1";
      user = "postgres";
      database = "dawarich_development";
      clean = false;
      extraArgs = [
        "--exclude-schema=tiger"
        "--exclude-schema=tiger_data"
        "--exclude-schema=topology"
        "--exclude-extension=postgis"
        "--exclude-extension=postgis_topology"
        "--exclude-extension=fuzzystrmatch"
        "--exclude-extension=postgis_tiger_geocoder"
      ];
    };

    # Backrest gets its own copy of the OneDrive remote: rclone rewrites the file when it refreshes the token.
    systemd.services.stack-backrest.preStart = ''
      [ -s /var/lib/stacks/backrest/rclone/rclone.conf ] ||
        install -D -m 0600 /run/secrets/backup/rclone_conf /var/lib/stacks/backrest/rclone/rclone.conf
    '';

    fleet.stacks = {
      # Web UI over the restic repos, viewer only (stacks/backrest/compose.yaml). LAN only.
      backrest.environment.DOMAIN = "local.isocloud.xyz";
      traefik = {
        enable = hasSecrets;
        envFile = true;
        environment = {
          DOMAIN = domain;
          LEGACY_DOMAIN = "local.isocloud.xyz";
        };
      };
      whoami.environment.DOMAIN = domain;
      # cut over from asgard 2026-12-19: serves the names asgard used to serve
      ntfy.environment.DOMAIN = "local.isocloud.xyz";
      # cut over from asgard 2026-12-19. Login (OIDC) needs local.isocloud.xyz, the one redirect Authelia knows.
      airtrail = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/airtrail.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      # cut over from asgard 2026-12-19. Never run this on two hosts: both would log in to the same store accounts.
      fgcr = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/fgcr.yaml;
        environment = {
          DOMAIN = "local.isocloud.xyz";
          FGCR_RUN_ON_STARTUP = "true";
          FGCR_SCHEDULER_HOURS = "12";
        };
      };
      # feldorn panel, Steam + Microsoft only (fgcr has the rest)
      fgc.environment = {
        DOMAIN = "local.isocloud.xyz";
        FGC_LOOP = "43200";
        FGC_MS_HOURS = "4";
      };
      # cut over from asgard 2026-12-19
      homepage = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/homepage.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      # D21 (2026-12-23): Pocket ID, passkey-only OIDC at id.isocloud.xyz; replaced Authelia + LLDAP, removed 2026-12-30 (homelab/fleet/pocket-id.md).
      pocket-id = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/pocket-id.yaml;
      };
      # Pocket ID login for apps without one (oauth2-proxy + Traefik forward-auth). Exits when Pocket ID is not up yet.
      login = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/login.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
        waitFor = [ "https://id.isocloud.xyz/.well-known/openid-configuration" ];
      };
      # cut over from asgard 2026-12-19
      ifsmigrering.environment.DOMAIN = "local.isocloud.xyz";
      vedlikehold.environment.DOMAIN = "local.isocloud.xyz";
      # cut over from asgard 2026-12-19 (public names go through asgard's Traefik bridge until wave 4)
      bentopdf.environment.DOMAIN = "local.isocloud.xyz";
      dnavviknord.environment.DOMAIN = "local.isocloud.xyz";
      # cut over from asgard 2026-12-19. Never run two copies: the mail rules poll the same mailbox.
      # COMPOSE_PROFILES=llm also starts paperless-gpt and paperless-mcp (loopback :5000, reached from asgard through an ssh tunnel).
      paperless = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/paperless.yaml;
        environment = {
          DOMAIN = "local.isocloud.xyz";
          COMPOSE_PROFILES = "llm";
        };
      };
      # cut over from asgard 2026-12-19. The app (profile `app`) must stay off on a fresh database until it is restored.
      dawarich = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/dawarich.yaml;
        environment = {
          DOMAIN = "local.isocloud.xyz";
          COMPOSE_PROFILES = "app";
        };
      };
      # ---- wave 3 (media), cut over from asgard 2026-12-19. The media stacks need the /data disk (mounts = [ "/data" ]: no disk, no start).
      # Never run these on two hosts: arr holds the only WireGuard key and the forwarded port.
      jellyfin = {
        mounts = [ "/data" ];
        environment.DOMAIN = "local.isocloud.xyz";
      };
      arr = {
        mounts = [ "/data" ];
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/arr.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      audiobookshelf = {
        mounts = [ "/data" ];
        environment.DOMAIN = "local.isocloud.xyz";
      };
      navidrome = {
        mounts = [ "/data" ];
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/navidrome.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      jellystat = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/jellystat.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      seerr.environment.DOMAIN = "local.isocloud.xyz";
      obsidian-ignis.environment.DOMAIN = "local.isocloud.xyz";
      samba = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/samba.yaml;
      };
      # cut over from asgard 2026-12-19. Kaneo is public (kaneo.isocloud.xyz) and uses OIDC: login only works on the unchanged names.
      kaneo = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/kaneo.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      mealie = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/mealie.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      # Smart-home pairing codes. LAN only.
      pairbasket = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/pairbasket.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      # OpenKNX Suite (KNX project editor and bus monitor). LAN only: it can program the bus.
      openknx = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/openknx.yaml;
        environment.DOMAIN = "local.isocloud.xyz";
      };
      # Pangolin tunnel client for site isolab, moved from asgard 2026-12-20. Never run a second newt with this id.
      newt = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/newt.yaml;
      };
      # Renovate: nightly one-shot job (fleet.jobs.renovate), moved from asgard 2026-12-20; the stack itself never runs as a service.
      renovate = {
        autostart = false;
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/renovate.yaml;
      };
      # cut over from asgard 2026-12-19. igotify (the iOS push bridge, profile "push") runs on exactly one host at a time.
      gotify = {
        envFile = true;
        secretsFile = ../../../../secrets/wizardtower/gotify.yaml;
        # Gotify exits when OIDC discovery fails, and igotify then never starts (boot of 2026-12-28)
        waitFor = [ "https://id.isocloud.xyz/.well-known/openid-configuration" ];
        environment = {
          DOMAIN = "local.isocloud.xyz";
          COMPOSE_PROFILES = "push";
        };
      };
    };

    # Static IP on the Trusted VLAN (192.168.68.0/24, untagged on vmbr0). UniFi's DHCP pool starts
    # at .51, so .18 cannot be handed out to anything else. DNS: AdGuard first, the UniFi gateway
    # as fallback. "en*" matches the virtio NIC whatever Proxmox's machine type names it
    # (ens18 on i440fx, enp6s18 on q35); Docker's br-*/veth* interfaces do not match.
    # Containers reach Traefik through this host's own address (fgcr -> https://gotify.local.isocloud.xyz).
    hardening.containerTCPPorts = [
      80
      443
    ];

    # announce a newly added address with a gratuitous ARP (the second address .13 moved here from asgard)
    boot.kernel.sysctl."net.ipv4.conf.all.arp_notify" = 1;
    networking.useDHCP = false;
    networking.useNetworkd = true;
    services.resolved.enable = true;
    systemd.network.networks."10-lan" = {
      matchConfig.Name = "en*";
      # 192.168.68.13 is asgard's old address: every DNS record, Pangolin target and client that says .13 now lands here (edge cutover 2026-12-20).
      address = [
        "192.168.68.18/24"
        "192.168.68.13/24"
      ];
      routes = [ { Gateway = "192.168.68.1"; } ];
      dns = [
        "192.168.68.16"
        "192.168.68.1"
      ];
      linkConfig.RequiredForOnline = "routable";
    };
  };
}
