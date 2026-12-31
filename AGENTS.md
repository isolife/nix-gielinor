# nix-gielinor: start here

Nix config for the owner's servers, Mac and desktop PC, plus every Docker Compose stack. This file only points; the content is in `README.md` and, for the longer notes, the private repo `isolife/homelab`.

## Where to go

| Task | Read |
|---|---|
| Which host does what | `README.md`: intro table, "Hosts in short" |
| Add or change a stack | `README.md`, "Stacks"; then `stacks/<name>/compose.yaml` and the host's `default.nix` |
| Deploy, dry run, rollback | `README.md`, "Deploy" |
| Update an image, Renovate, version pins | `README.md`, "Updates"; reasons for the pins in `renovate.json` |
| Secrets | `README.md`, "Secrets"; rules in `.sops.yaml` |
| A server feature (backup, alerts, dumps, MCP) | `README.md`, "Features"; code in `modules/server/` |
| Add a host | `README.md`, "Add a host" |
| fairyring (the public VPS) | `~/homelab/fleet/fairyring.md`, all of it, before any change |
| The Mac (`lumbridge`) | `~/homelab/fleet/lumbridge.md` |
| The desktop PC (`varrock`) | `~/homelab/fleet/varrock.md` |
| Login (Pocket ID) | `~/homelab/fleet/pocket-id.md` |
| Where a stack came from, sources of `:local` images | `~/homelab/fleet/migration.md` |
| How something was done earlier | `~/homelab/fleet/archive/` (finished plans, not kept current) |

Outside this repo, in `isolife/homelab` (`~/homelab` on ops): `CLAUDE.md` for the whole lab, `DECISIONS.md` for why, `TASKS.md` for open work.

## Rules

- This repo is meant to be public: only config, scripts, encrypted secrets and how to use them. Plans, logs, tasks, runbooks, findings
  and anything personal go in `homelab` (`fleet/`, `TASKS.md`, `DECISIONS.md`). No real names, email addresses or locations here.
- Don't deploy, restart, push or delete without the owner's yes. Every change to fairyring is confirmed separately.
- Edit this repo and deploy from ops. Never edit `/etc/stacks` or a host by hand. The owner switches the Mac and varrock himself.
- `deploy.sh` ships the working tree, uncommitted edits included. Commit first, and read the unit list from `DRY_RUN=1` before the real run.
- Any edit in `stacks/<name>/`, even a comment, makes the next deploy reload that stack.
- Never run `docker compose down -v` without a yes. Never print a secret; say where it lives.
- Published ports need a bind address, and only `socket-proxy` mounts the Docker socket. `nix flake check` enforces both.
- Never change `host.state.version`.
- Bigger changes go on a branch in their own worktree. `~/nix-gielinor` on ops stays deployable.

## Check your work

1. `git add` new files first: flakes only see tracked files.
2. `nix flake check`, without `--no-build`.
3. A change that should change nothing: `nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.outPath` is the same before and after.
