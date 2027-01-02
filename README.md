# nix-gielinor

Nix config for the owner's servers, Mac and desktop PC. On the servers Nix manages the **host**; services are plain Docker Compose files in
`stacks/`, each run by a systemd unit. One flake, five hosts, all on the 26.11 release:

| Host | What | Where | Runs |
|---|---|---|---|
| `ops` | Jump host, builder and deployer | Proxmox VM110, `192.168.68.21`, 2 cores / 3 GiB | No containers, no public service. Checkouts of `nix-gielinor`, `homelab`; `gh`, `sops`, `rclone`; heartbeat probe for Home Assistant |
| `wizardtower` | The Docker host | Proxmox VM109, `192.168.68.18` + `.13` (front door), 6 cores / 10 GiB | Every LAN stack (31 compose stacks + the Renovate job), Hermes' MCP servers, nightly DB dumps, off-host backup, Renovate |
| `fairyring` | Internet-facing VPS (formerly `bifrost`) | RackNerd KVM, 1 vCPU / 1 GiB, static IPv4 | `stacks/pangolin` only: Pangolin + Gerbil + Traefik for every public `*.isocloud.xyz` name |
| `lumbridge` | The owner's Mac (`MacOS` in nix-fleet until 2026-12) | MacBook Air, nix-darwin | GUI apps from Homebrew, CLI tools and dotfiles from Nix. Everything about it: `~/homelab/fleet/lumbridge.md` |
| `varrock` | The owner's desktop PC | At home, NixOS next to Windows on another disk | COSMIC, NVIDIA, games. Deployed from ops, or switches itself. Everything about it: `~/homelab/fleet/varrock.md` |

Background and decisions live in `isolife/homelab` (`CLAUDE.md`, `DECISIONS.md`; D19 = fairyring, D22 = the Mac).
The old repo `isolife/nix-fleet` is archived (read-only); it holds the config of the parked loki.

## Layout
```
flake.nix                    inputs + import-tree ./modules (never edited for new hosts/features)
modules/
  flake/                     flake-parts glue, dev shell, checks (stack lint)
  hosts/options.nix          the `host` option every feature reads (name, system, role, user, stateVersion)
  hosts/ssh-keys.nix         public SSH keys, defined once; host files use `config.sshKeys.<name>`
  hosts/nixos/<host>/        default.nix (what the host is and runs) + _hardware.nix, _disko.nix, other _*.nix
  hosts/darwin/<host>/       a Mac: default.nix + _apps.nix (apps and Dock)
  base/                      every host: nix, users, sudo, ssh/firewall hardening, sops, home-manager, packages
                             (`nixos.base` for servers, `darwin.base` for Macs)
  desktop/                   Macs: Homebrew, macOS settings. NixOS: desktop basics, COSMIC, NVIDIA. Both: theme
  server/                    opt-in features (below)
  home/                      home-manager: base.nix for every user, the rest opt-in per host (zsh, git, ssh, …).
                             A Mac app with config has its cask here too (kitty.nix, claude.nix)
stacks/<name>/               compose.yaml (+ config files), one directory per stack
secrets/                     sops files (see Secrets)
scripts/                     deploy, secret bootstrap, one-off cutover scripts, Pangolin resources
AGENTS.md, CLAUDE.md         entry point for AI agents: where to look, and the rules
.github/workflows/           the check that runs on every PR (see Updates)
renovate.json                what Renovate may update in this repo, and the pins with their reasons
```
Files starting with `_` are skipped by import-tree; the host imports them explicitly.

## Features (`modules/server/`)
Each is a NixOS module a host lists in its `nixosConfigurations.<host>` modules.

| Module | Option | What it does | Used by |
|---|---|---|---|
| `docker.nix` | `fleet.docker.networks` | Docker with an address pool that can't collide with the LAN, log rotation, shared networks created before any stack | wizardtower, fairyring |
| `stacks.nix` | `fleet.stacks.<n>` | `stacks/<n>/compose.yaml` -> `stack-<n>.service` (see Stacks) | wizardtower, fairyring |
| `jobs.nix` | `fleet.jobs.<n>` | Timer that does `compose run --rm` of a stack's service (Renovate, nightly) | wizardtower |
| `dumps.nix` | `fleet.dumps.<n>` | Nightly verified `pg_dump` (02:45) to `/var/lib/stacks/_dumps`, keeps 14 | wizardtower |
| `backup.nix` | `fleet.backup` | Nightly restic (04:30) to OneDrive via rclone, prune + check, pings healthchecks.io | wizardtower |
| `alerts.nix` | `fleet.alerts` | Every 15 min: disk, failed units, memory/swap/PSI, OOM kills -> ntfy `homelab-alerts` | wizardtower, ops |
| `heartbeat.nix` | `fleet.heartbeat` | Dead-man's switch to healthchecks.io every 5 min; `probes` for hosts that can't run it (HA); `ownUrl` for the public host | all three |
| `mcp.nix` | `fleet.mcp` | Hermes' MCP servers: `ssh -T mcp@wizardtower <server>`, ForceCommand, one pinned locked-down image per server | wizardtower |

`base/hardening.nix` turns the safety rules into build failures: ssh key-only, no root login, only the admin user (and
`hardening.extraSshUsers`), no `docker` group, and the firewall may open only the ports listed in
`hardening.allowedTCPPorts` / `allowedUDPPorts` / `containerTCPPorts`.

## Hosts in short
- **ops**: static IP, DNS via AdGuard (`.16`). `gh` is wrapped to read its token from sops. Its ssh config is the
  inventory everything uses by name (`proxmox`, `wizardtower`, `fairyring` (old alias `bifrost`), `homeassistant`, `z2m`, `mqtt`,
  `adguard`, `loki`, `asgard`) plus one GitHub deploy key per repo (`github-nix-gielinor`, `github-homelab`).
- **wizardtower**: disks `scsi0` root (80G), `scsi1` `/var/lib/stacks` (100G, all stack data), `scsi2` `/data` (2 TB
  media disk, `nofail`, `backup=0` in Proxmox). Holds `.13`, asgard's old address, so every DNS record and Pangolin
  target that says `.13` lands here. Traefik serves `*.local.isocloud.xyz` (and `*.tower.local.isocloud.xyz`) with
  wildcard certificates by Cloudflare DNS-01. RuneLite/Bolt (`runelite.nix`) come from the Nix store into a stock
  desktop container.
- **fairyring**: TCP 22/80/443 accept Norwegian IPv4 only (nftables set from RIPE, daily refresh, fails closed);
  WireGuard UDP 51820/21820 open. Pangolin adds a second country rule from a DB-IP database. Pangolin's config and
  Traefik's static config are rendered from sops (`_pangolin.nix`); the badger plugin comes from the Nix store, so
  Traefik downloads nothing at start. Integration API on loopback `127.0.0.1:3003` only (ops uses it over an ssh
  tunnel, `scripts/pangolin-resources.sh`). No `fleet.alerts` (ntfy is LAN only); the heartbeat is its alert path.
  Details, cutover and test-VM notes: `~/homelab/fleet/fairyring.md`.

## Stacks
- `fleet.stacks.<n> = { };` in the host file runs `stacks/<n>/compose.yaml` as `stack-<n>.service`. The compose
  directory goes into the Nix store and is linked at `/etc/stacks/<n>` (read-only). **Edit the repo and deploy;
  never edit `/etc/stacks`.**
- Persistent data under `${STACK_DATA}` (`/var/lib/stacks/<n>`).
- A deploy reloads (`compose up -d`) a stack whose compose dir or `environment` changed; `restartIfChanged = false`,
  so a docker-compose bump doesn't take every stack down. A reload skips ExecStartPre, so after a sops or config-file
  change run `sudo systemctl restart stack-<n>` and check the container.
- Options: `environment` (plain vars, e.g. `DOMAIN`), `envFile = true` + `secretsFile` (sops dotenv under
  `stacks.<n>.env`), `mounts = [ "/data" ]` (no disk, no start, instead of an empty bind mount), `autostart = false`
  (installed, started by hand or by a `fleet.jobs` timer), `enable`.
- `nix flake check` rejects a published port without a bind address (`"8081:80"`: Docker bypasses the NixOS
  firewall; write `127.0.0.1:8081:80`) and any service other than `socket-proxy` mounting the Docker socket.
- Shared network `traefik`: stacks join it and label themselves (`stacks/whoami/compose.yaml` is the smallest example).
- Some stacks must never run on two hosts at once (arr: WireGuard key and forwarded port; paperless: mail rules;
  newt: site id; fgcr; gotify's push bridge). The host file says so next to each.

Running on wizardtower: airtrail, arr, audiobookshelf, backrest, bentopdf, dawarich, dnavviknord, fgc, fgcr, gotify, homepage,
ifsmigrering, jellyfin, jellystat, kaneo, mealie, navidrome, newt, ntfy, obsidian-ignis, openknx, pairbasket, paperless, runelite, samba,
pocket-id (passkey OIDC at id.isocloud.xyz, replacing sso: D21, homelab/fleet/pocket-id.md), seerr, traefik, vedlikehold, whoami, plus renovate as a nightly job. On fairyring: pangolin.

### Add a stack
1. `stacks/<n>/compose.yaml`: pinned tag + digest, explicit bind addresses, data under `${STACK_DATA}`.
2. Host file: `fleet.stacks.<n> = { };` (secrets: `envFile = true; secretsFile = ../../../../secrets/<host>/<n>.yaml;`).
   Add a `fleet.dumps.<n>` entry if it has a Postgres database, and a backup exclude for its raw DB directory.
3. `git add`, `nix flake check`, deploy (below), check the container and its Traefik name.

## Deploy (from ops)
ops builds everything; the hosts never need to evaluate the flake. Work in `~/nix-gielinor` on ops (`git pull` first),
`nix flake check` before every deploy.

`./scripts/deploy.sh <host>` does all three hosts: builds on ops, `nix copy`s, shows which units change, then switches
inside `systemd-run` (the switch finishes even if it restarts sshd or the network and ssh drops), and checks the result
(running system = the build, no failed units). A stack whose reload fails (usually a registry rate limit) keeps its old
containers: the script names it, retries it once after 30 s and exits 1 if it still fails. On fairyring it only reports.

| Host | Command | Notes |
|---|---|---|
| wizardtower | `./scripts/deploy.sh wizardtower` | |
| ops | `./scripts/deploy.sh ops` | switches locally, no ssh (`sudo nixos-rebuild --flake` fails: root can't open iso's git repo) |
| fairyring | `./scripts/deploy.sh fairyring` | internet-facing: always shows the unit changes and asks `[y/N]`; confirm every change with the owner first |

- **Automatic rollback** (`scripts/rollback-guard.sh`): the new system is activated but becomes the boot default only after the script
  has come back over a new ssh connection. No confirmation within 120 s after the switch (fairyring 180 s): the host returns to the
  previous system by itself; a reboot in that window does the same. fairyring must also answer on `pangolin.isocloud.xyz`, and ops'
  ssh port must answer from wizardtower. A failed unit or stack reload does not trigger it, and it can't undo data changes (a
  database migration). `ROLLBACK=0` turns it off: needed when the deploy changes the host's own IP or ssh port. `HEALTH_CMD=""`
  skips the extra check, e.g. to deploy a fix while Pangolin is down.
- `DRY_RUN=1 ./scripts/deploy.sh <host>`: build, copy and list the changing units, don't switch. `CONFIRM=1` asks on any host.
- A `docker-*` / `stack-*` unit in the change list means containers can restart; check those afterwards.
- Prove what runs: `readlink /run/current-system` on the host must equal
  `nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.outPath` from the deployed commit.
- A refactor that should change nothing: build before and after; identical store path = no change.
- Kernel/channel upgrade of wizardtower: `switch-to-configuration boot` + one reboot (an outage of every stack).
  `qm snapshot 109` fails on the thick 2 TB disk; snapshot the OS + stacks zvols under fsfreeze instead.
- Rollback: `sudo nixos-rebuild switch --rollback`, or the boot menu (Proxmox console; RackNerd VNC for fairyring,
  where iso keeps a console password).
- The Mac isn't deployed from ops: `git pull` and `just mac-switch` on the Mac. `nix flake check` on ops evaluates it.
- varrock: `just deploy varrock` while the PC is on, or `git pull` and `just os-switch` on the PC.
- Other builders: `deploy.sh <host> <user@target> target|ssh://builder|sync` (build on the host, on another machine,
  or rsync + `nixos-rebuild` on the host). fairyring's 1 GiB can't build: keep the default (`local`).

## Secrets
sops + age, decrypted at boot by sops-nix with each host's ssh host key.

| File | Recipients |
|---|---|
| `secrets/wizardtower.yaml`, `secrets/wizardtower/<stack>.yaml` | operator (Mac), recovery (1Password), wizardtower |
| `secrets/ops/<name>.yaml` | operator, recovery, ops |
| `secrets/fairyring.yaml` | operator, recovery, fairyring. **Not ops**: the public box's secrets stay off the LAN builder |

- Rules are in `.sops.yaml`; extra public recipients in `secrets/recipients.txt`.
- ops can't decrypt wizardtower's or fairyring's files. New secrets and edits are made on the Mac with the operator
  key (`~/.config/sops/age/keys.txt`): `sops secrets/<file>.yaml`, or pipe a value straight into `sops encrypt
  --filename-override <path>`. Never paste a secret into chat, a compose file or a plaintext file.
- One file per stack (`secrets/<host>/<stack>.yaml`) can be created without decrypting anything else.
- Recovery key: private half in 1Password (`fleet recovery age key`); to use it, save the note as
  `~/.config/sops/age/keys.txt`.
- New host: `scripts/bootstrap-secrets.sh <host>` creates `secrets/<host>.yaml` for your key + the host key (via
  `ssh-to-age`); add a `.sops.yaml` rule. Until a host's sops file exists its config doesn't evaluate, and
  `nix flake check` fails for everyone, so commit the real file before merging the host.

## Updates
- Self-hosted Renovate runs nightly on wizardtower (`fleet.jobs.renovate`, `stacks/renovate`) against this
  repo (`isolife/nix-gielinor`). Image patch and minor PRs open by themselves (max 2 per run, 5 open at a time). Majors, digests, the lock file and
  the critical stacks (traefik, newt, pocket-id, pangolin, gluetun, socket-proxy) wait for a tick on the
  Dependency Dashboard issue. Nothing merges or deploys by itself. `renovate.json` holds the pins and
  why (Homepage, Tika 3, Gotenberg 8, DB majors, radarr/prowlarr majors, …): read the rule before overriding one.
- Every PR is checked on GitHub (`.github/workflows/check.yml`): `nix flake check`, plus a build of ops and fairyring when
  `flake.lock` changed. Merge only when it is green. It doesn't pull or start images, and it never merges or deploys.
- Merge on GitHub, `git pull` in `~/nix-gielinor` on ops, deploy. A digest-only batch restarts every stack in it: check newt (Pangolin
  tunnel) and gluetun (arr VPN) right after.
- `nixos-26.11` is a branch: `nix flake update` moves within it; the next release is a manual bump
  (`nixpkgs` + `home-manager release-*`), built and diffed (`nix store diff-closures`) before deploying. Never change
  `host.state.version`.
- `pkgs.unstable.<name>` for the odd package that must be newer (Bolt, RuneLite).

### Update an image yourself (checklist)
For wizardtower stacks. One action per line; tick as you go.

**Pick and merge**

1. ☐ GitHub → [`isolife/nix-gielinor`](https://github.com/isolife/nix-gielinor/pulls) → **Pull requests**: patch and minor updates are already there. Not there: Issues →
   **Dependency Dashboard**, tick the update.
2. ☐ Ticked something and want the PR now instead of after the 00:00 run? Mac: `ssh ops 'ssh wizardtower sudo systemctl start job-renovate'`, wait ~5 min.
3. ☐ Open the PR, read the release notes it links (breaking changes, migrations). **Files changed** shows only the
   `compose.yaml` you expect.
4. ☐ Wait until `check` on the PR is green, then **Squash and merge**. Red: don't merge, open its log.

**Deploy (from the Mac)**

5. ☐ `ssh ops`
6. ☐ `cd ~/nix-gielinor && git pull`
7. ☐ `CONFIRM=1 ./scripts/deploy.sh wizardtower` (lists the units, then asks before switching)
8. ☐ The unit list shows `stack-<name>.service`: answer `y`. Other `stack-*` / `docker-*` units you didn't expect: answer `N`,
   they are other changes waiting to deploy. After `y`, the last line says `current-system OK, state running`.
   `STILL FAILED`: that stack still runs the old version. Wait a few minutes, then run the reload command it prints.

**Check**

9. ☐ `ssh wizardtower 'sudo docker ps | grep <name>'`: the new tag, `Up About a minute`, `(healthy)` where it has a health check.
   (`systemctl status stack-<name>` keeps its old "active since" date: a deploy reloads, it doesn't restart.)
10. ☐ `ssh wizardtower 'sudo docker logs --since 10m <container> 2>&1 | grep -iE "error|exception|migrat"'`: nothing alarming.
11. ☐ Open the app in the browser (`https://<name>.local.isocloud.xyz`).
12. ☐ Weekly digest group only: a public name works from the phone on mobile data (newt), qBittorrent loads (gluetun).
13. ☐ `exit`

**Rollback**

14. ☐ GitHub: open the merged PR → **Revert** → merge the revert PR.
15. ☐ Repeat steps 5-12. If the new version migrated its database, the old one may not start on it: stop and ask Hermes.

**Don't do these alone**
- ☐ Pangolin / Gerbil / Traefik in `stacks/pangolin` (fairyring, internet-facing): different deploy, see Deploy above; ask Hermes.
- ☐ **Lock file maintenance** (`flake.lock`): can bring a new kernel = wizardtower reboot = every stack down. Quiet time, or ask Hermes.
- ☐ Anything held in `renovate.json` (Homepage, Tika, Gotenberg, database majors, radarr/prowlarr majors): read the rule's description first.
- ☐ Local Traefik (`stacks/traefik`): after deploy, check two `*.local.isocloud.xyz` names load with a valid certificate.

## Tooling
- ops has `nix`, `nixfmt`, `deadnix`, `sops`, `age`, `ssh-to-age`, `yq`, `jq`, `python3`. `just` and `shellcheck` are in
  the dev shell (`nix develop`); the `justfile` recipes wrap `nix flake check`, `bootstrap-secrets.sh` and
  `deploy.sh`.
- `nix fmt` (or `just fmt`) formats every `.nix` file with nixfmt (via `nixfmt-tree`); `nixfmt --check <files>` to check only.
- Commits from ops go to `main` and are pushed with the deploy key (`origin` = `git@github-nix-gielinor:isolife/nix-gielinor.git`).

## Add a host
1. Copy the closest `modules/hosts/nixos/<host>/`, change the `host` block, `_hardware.nix` and `_disko.nix`.
   Login keys come from `config.sshKeys` (`modules/hosts/ssh-keys.nix`); add a new machine's key there.
2. Work in a worktree on a branch (`git worktree add -b <host> ~/nix-gielinor-<host> main`); build with a throwaway sops file.
3. Install with `nix run github:nix-community/nixos-anywhere -- --flake .#<host> root@<ip>` (wipes the disks; needs
   more than ~1 GiB RAM, which is why fairyring was switched in place instead).
4. Real secrets file + `.sops.yaml` rule, merge, deploy.

## History and longer notes
The runbooks, plans and migration history are in the private docs repo (`isolife/homelab`, `fleet/`). `scripts/edge-cutover.sh` and
`scripts/fairyring-secrets.sh` are one-off cutover scripts kept for reference.
