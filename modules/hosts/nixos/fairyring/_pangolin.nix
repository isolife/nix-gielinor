{
  config,
  pkgs,
  ...
}:

let
  stack = config.fleet.stacks.pangolin;
  domain = "isocloud.xyz";
  dashboard = "pangolin.${domain}";
  ph = config.sops.placeholder;

  # Traefik plugin used by Pangolin for its auth checks. Loaded as a LOCAL plugin from the Nix store, so Traefik
  # downloads nothing at start (a failed plugin download took the old box down on 2026-11-18).
  # To bump: new rev + `nix run nixpkgs#nix-prefetch-github -- fosrl badger --rev <tag>`, and read Pangolin's
  # release notes for the badger version it expects (install/main.go, BadgerVersion).
  badger = pkgs.fetchFromGitHub {
    owner = "fosrl";
    repo = "badger";
    rev = "v1.8.0";
    hash = "sha256-EOTti6Ais9RUnBVK35cysHPONR30oVR6fd3rDlYW1GI=";
  };

  # Pangolin's config.yml (https://docs.pangolin.net/self-host/advanced/config-file). Rendered by sops because it
  # holds server.secret and the Traefik config token; JSON is valid YAML.
  pangolinConfig = {
    gerbil = {
      start_port = 51820;
      base_endpoint = dashboard;
    };
    app = {
      dashboard_url = "https://${dashboard}";
      log_level = "info";
      telemetry.anonymous_usage = false;
    };
    # One wildcard certificate for *.isocloud.xyz by Cloudflare DNS-01: port 80 is closed outside Norway,
    # so Let's Encrypt's HTTP-01 could not reach it.
    domains.domain1 = {
      base_domain = domain;
      cert_resolver = "letsencrypt";
      prefer_wildcard_cert = true;
    };
    server = {
      secret = ph."pangolin/server_secret";
      # Integration API (REST, API-key auth). Published on the host's loopback only (compose), no Traefik route:
      # reached from ops through an ssh tunnel. ops already has ssh + sudo here, so its key adds no new reach.
      integration_port = 3003;
      # DB-IP country database for country access rules (_geoip.nix); path inside the container (cwd /app)
      maxmind_db_path = "./config/geoip/dbip-country.mmdb";
      cors = {
        origins = [ "https://${dashboard}" ];
        methods = [
          "GET"
          "POST"
          "PUT"
          "DELETE"
          "PATCH"
        ];
        allowed_headers = [
          "X-CSRF-Token"
          "Content-Type"
        ];
        credentials = false;
      };
    };
    # Only Traefik, with this bearer token, may read the generated Traefik config (every backend and custom header).
    traefik.config_token = ph."pangolin/traefik_token";
    flags = {
      require_email_verification = false;
      disable_signup_without_invite = true;
      disable_user_create_org = false;
      allow_raw_resources = true;
      enable_integration_api = true;
    };
  };

  # Traefik's static configuration. Also a sops template: the HTTP provider sends the same bearer token.
  traefikStatic = {
    global = {
      checkNewVersion = false;
      sendAnonymousUsage = false;
    };
    log = {
      level = "INFO";
      format = "json";
    };
    # One JSON line per request on stdout, so Docker rotates it (3 x 10 MB, lost when the container is recreated).
    # Query strings can hold tokens and are dropped; of the headers only the user agent is kept.
    accessLog = {
      format = "json";
      fields = {
        queryParameters.defaultMode = "drop";
        headers = {
          defaultMode = "drop";
          names.User-Agent = "keep";
        };
      };
    };
    ping.entryPoint = "web";
    entryPoints = {
      web.address = ":80";
      websecure = {
        address = ":443";
        transport.respondingTimeouts.readTimeout = "30m";
        http = {
          tls.certResolver = "letsencrypt";
          # as on wizardtower: apps that put encoded characters in a path (Obsidian, Paperless, Jellyfin plugins)
          encodedCharacters = {
            allowEncodedSlash = true;
            allowEncodedQuestionMark = true;
          };
        };
      };
    };
    certificatesResolvers.letsencrypt.acme = {
      caServer = "https://acme-v02.api.letsencrypt.org/directory";
      email = ph."pangolin/acme_email";
      storage = "/letsencrypt/acme.json";
      dnsChallenge = {
        provider = "cloudflare";
        resolvers = [
          "1.1.1.1:53"
          "1.0.0.1:53"
        ];
      };
    };
    experimental.localPlugins.badger.moduleName = "github.com/fosrl/badger";
    providers = {
      http = {
        endpoint = "http://pangolin:3001/api/v1/traefik-config";
        pollInterval = "5s";
        headers.Authorization = "Bearer ${ph."pangolin/traefik_token"}";
      };
      file.filename = "/etc/traefik/dynamic_config.yml";
    };
    # Resources are reached through newt tunnels, often with self-signed certificates behind them
    serversTransport.insecureSkipVerify = true;
  };
in
{
  # Gerbil runs the WireGuard endpoints; loading the module on the host means the container needs no SYS_MODULE
  boot.kernelModules = [ "wireguard" ];

  fleet.stacks.pangolin.environment = {
    # Paths only (no secret values): compose mounts them into the containers
    TRAEFIK_STATIC = config.sops.templates."pangolin/traefik.yml".path;
    TRAEFIK_DYNAMIC = "${stack.source}/dynamic_config.yml";
    CF_TOKEN_FILE = config.sops.secrets."cloudflare/dns_token".path;
    BADGER_SRC = "${badger}";
  };

  sops.secrets."pangolin/server_secret" = { };
  sops.secrets."pangolin/traefik_token" = { };
  sops.secrets."pangolin/acme_email" = { }; # Let's Encrypt contact
  sops.secrets."cloudflare/dns_token".restartUnits = [ "stack-pangolin.service" ];
  sops.templates."pangolin/config.yml" = {
    content = builtins.toJSON pangolinConfig;
    restartUnits = [ "stack-pangolin.service" ];
  };
  sops.templates."pangolin/traefik.yml" = {
    content = builtins.toJSON traefikStatic;
    restartUnits = [ "stack-pangolin.service" ];
  };

  # Pangolin's migrations may write config.yml, so it gets a fresh writable copy at every start instead of a read-only mount
  systemd.services.stack-pangolin.preStart = ''
    install -d -m 0750 ${stack.dataDir}/config ${stack.dataDir}/config/letsencrypt
    install -m 0600 ${
      config.sops.templates."pangolin/config.yml".path
    } ${stack.dataDir}/config/config.yml
  '';
}
