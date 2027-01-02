#!/usr/bin/env bash
# Build a host's NixOS configuration and switch the host to it. Run from ops (~/nix-gielinor).
# Adapted from dreamsofcode-io/nixos-vps scripts/deploy.sh (MIT).
#
#   deploy.sh <host> [user@target] [builder]
#     host     wizardtower | ops | fairyring | ...  (nixosConfigurations.<host>)
#     target   default iso@<host> (the ssh alias), deploy@varrock for the desktop. Deploying the machine you're on (ops) switches locally, no ssh.
#     builder  local   (default) build here (needs x86_64-linux Nix: ops), nix copy, switch on the host
#              target  build on the host itself
#              ssh://user@host  build on another machine and copy the result
#              sync    rsync this checkout to ~/nix-gielinor on the host and run nixos-rebuild there (no Nix needed here)
#
#   Environment:
#     DRY_RUN=1   build, copy and show what would restart, but don't switch
#     CONFIRM=1   ask before switching (always on for hosts in CONFIRM_HOSTS)
#     ROLLBACK=0  switch without automatic rollback. Needed when the deploy moves the host itself (new IP or ssh port)
#     ROLLBACK_AFTER  seconds the host waits for confirmation after the switch (default 120, fairyring 180)
#     SWITCH_MAX  seconds the switch itself may take before the host rolls back (default 1200; image pulls count)
#     HEALTH_CMD  command run here that must succeed before a deploy is confirmed (defaults for fairyring and ops below; "" = none)
#     CONFIRM_HOSTS  default "fairyring" (internet-facing: show the unit changes and ask first)
#
# The switch runs as a transient systemd unit (systemd-run --wait --pipe): if it restarts sshd or the network and the ssh
# session drops, the switch still finishes on the host instead of dying half-way.
#
# Automatic rollback (scripts/rollback-guard.sh, runs on the host): the new system is activated but not made the boot default.
# After the switch this script opens a NEW ssh connection and confirms; only then is it kept. No confirmation in time (firewall,
# network or ssh broken, or this script was interrupted): the host goes back by itself. A failed unit or stack reload does not
# trigger it, and it can't undo data changes such as a database migration.
#
# A stack whose reload fails (e.g. the registry rate-limits a pull) keeps its old containers and still counts as active,
# so `systemctl --failed` misses it. The script reads failed reloads from the journal and retries each stack once
# (not on fairyring: there it only reports). Exit code 1 if something is still failed.
set -euo pipefail

name="${1:?usage: deploy.sh <host> [user@target] [builder]}"
target="${2:-}"
if [[ -z "$target" ]]; then
  target="iso@$name"
  [[ "$name" != varrock ]] || target="deploy@varrock" # iso has no passwordless sudo on the desktop
fi
builder="${3:-local}"
confirm_hosts="${CONFIRM_HOSTS:-fairyring}"
confirm="${CONFIRM:-0}"
[[ " $confirm_hosts " == *" $name "* ]] && confirm=1

[[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]] || { echo "Invalid host name" >&2; exit 1; }
ssh_options=()
[[ -z "${NIX_SSHOPTS:-}" ]] || read -r -a ssh_options <<<"$NIX_SSHOPTS"

rollback="${ROLLBACK:-1}"
rollback_after="${ROLLBACK_AFTER:-120}"
health_default=""
case "$name" in
fairyring)
  # The Pangolin login page through the public address (a plain name lookup could answer with the LAN address)
  health_default="curl -fsS -o /dev/null --max-time 10 --resolve pangolin.isocloud.xyz:443:172.245.178.249 https://pangolin.isocloud.xyz/"
  rollback_after="${ROLLBACK_AFTER:-180}" # Pangolin needs a while to start on 1 vCPU
  ;;
ops)
  # ops can't judge its own reachability: another host tries its ssh port
  health_default="ssh -o BatchMode=yes -o ConnectTimeout=5 wizardtower 'timeout 5 bash -c \"</dev/tcp/192.168.68.21/22\"'"
  ;;
esac
health_cmd="${HEALTH_CMD-$health_default}"
[[ "$rollback_after" =~ ^[0-9]+$ ]] || { echo "ROLLBACK_AFTER must be a number of seconds" >&2; exit 1; }

# Deploying the machine this runs on: no ssh, no copy
self=0
[[ "$name" == "$(hostname -s)" ]] && self=1

on_host() { # run a command on the target (or here when self)
  if [[ $self == 1 ]]; then bash -c "$1"; else ssh "${ssh_options[@]}" "$target" "$1"; fi
}

# Like on_host, but never over a connection that was already open: a shared or established one keeps working after a firewall
# or sshd change that locks everyone else out.
on_host_fresh() {
  if [[ $self == 1 ]]; then
    bash -c "$1"
  else
    ssh -n "${ssh_options[@]}" -o ControlMaster=no -o ControlPath=none -o BatchMode=yes -o ConnectTimeout=8 \
      -o ServerAliveInterval=5 -o ServerAliveCountMax=2 "$target" "$1"
  fi
}

if [[ $self == 0 ]]; then
  # Fail on authentication before starting a long build.
  ssh "${ssh_options[@]}" "$target" true
fi

if [[ "$builder" == sync ]]; then
  [[ $self == 0 ]] || { echo "sync makes no sense for the local host" >&2; exit 1; }
  # The checkout (with .git, so the flake is a git tree) goes to ~/nix-gielinor; the host builds and switches.
  rsync -a --delete --exclude result --exclude .direnv -e "ssh ${ssh_options[*]}" ./ "$target:nix-gielinor/"
  ssh "${ssh_options[@]}" -t "$target" "cd nix-gielinor && nixos-rebuild switch --sudo --flake '.#$name'"
  exit 0
fi

flake_attr=".#nixosConfigurations.$name.config.system.build.toplevel"
nix_flags=(--extra-experimental-features "nix-command flakes")
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

case "$builder" in
local)
  system_path=$(nix "${nix_flags[@]}" build "$flake_attr" --out-link "$tmp/system" \
    --print-out-paths --no-update-lock-file) || {
    echo "Local builds need an x86_64-linux Nix. Use builder 'target' (build on the host) or a remote builder." >&2
    exit 1
  }
  ;;
*)
  [[ $self == 0 ]] || { echo "Use builder 'local' for the local host" >&2; exit 1; }
  [[ "$builder" != target ]] || builder="$target"
  [[ "$builder" == *://* ]] || builder="ssh-ng://$builder"
  system_path=$(nix "${nix_flags[@]}" build --eval-store auto --store "$builder" \
    --no-link --print-out-paths --no-update-lock-file "$flake_attr")
  ;;
esac
[[ "$system_path" =~ ^/nix/store/[a-z0-9]{32}-[a-zA-Z0-9+._=-]+$ ]] || {
  echo "Builder returned an invalid system path: $system_path" >&2
  exit 1
}

# Copy only when the build did not already happen on the target.
if [[ $self == 0 && "$builder" != "ssh-ng://$target" ]]; then
  copy_from=()
  [[ "$builder" == local ]] || copy_from=(--from "$builder")
  nix "${nix_flags[@]}" copy --substitute-on-destination --no-check-sigs \
    "${copy_from[@]}" --to "ssh-ng://$target" "$system_path"
fi

# What changes: compare the unit files of the running system with the new one, on the host.
# Not while an earlier deploy is unconfirmed: its system may be gone in a minute, and must not become the one to roll back to.
if on_host "systemctl list-units --no-legend --plain 'fleet-guard-*' | grep -q ."; then
  echo "Another deploy to $name is still waiting for its confirmation. Not switched; try again in a few minutes." >&2
  exit 1
fi
live=$(on_host "readlink -f /run/current-system")
if [[ "$live" == "$system_path" ]]; then
  echo "$name already runs $system_path: nothing to switch."
  exit 0
fi
echo "== $name: units added/removed/changed (live -> new)"
units() { echo "cd $1/etc/systemd/system && for f in *; do [ -L \"\$f\" ] && echo \"\$f \$(readlink -f -- \"\$f\")\"; done"; }
on_host "diff <($(units "$live")) <($(units "$system_path")) | sed -n 's/^[<>] \([^ ]*\) .*/  \1/p' | sort -u | grep . || echo '  (none)'" || true
echo "   (a changed unit is reloaded or restarted by the switch; docker-*/stack-* means containers can restart)"

if [[ "${DRY_RUN:-0}" == 1 ]]; then
  echo "DRY_RUN: built and copied $system_path, not switched."
  exit 0
fi
if [[ $confirm == 1 ]]; then
  read -r -p "Switch $name to $system_path? [y/N] " ans
  [[ "$ans" == y || "$ans" == Y ]] || { echo "Not switched."; exit 1; }
fi

# Units whose reload failed since $1 (epoch seconds, the host's clock)
failed_reloads() {
  on_host "sudo journalctl --since @$1 JOB_TYPE=reload JOB_RESULT=failed -o verbose --output-fields=UNIT --no-pager \
    | sed -n 's/^ *UNIT=//p' | sort -u"
}

# Report failed reloads since $1, retry stacks once; sets reload_failed to what is still failed
retry_failed_reloads() {
  local units u
  reload_failed=""
  units=$(failed_reloads "$1")
  [[ -n "$units" ]] || return 0
  echo "== $name: FAILED TO RELOAD, still on the old containers:"
  for u in $units; do
    echo "  $u"
    on_host "sudo journalctl -u '$u' --since @$1 -o cat --no-pager | grep -i error | tail -n 2 | cut -c1-220 | sed 's/^/      /'" || true
  done
  if [[ "$name" != fairyring && "$units" == *stack-* ]]; then
    echo "   retrying the stacks once in 30 s..."
    sleep 30
  fi
  for u in $units; do
    if [[ "$name" != fairyring && "$u" == stack-* ]] && on_host "sudo systemctl reload '$u'"; then
      echo "  $u: retry OK"
    else
      echo "  $u: STILL FAILED. By hand, on $name: sudo systemctl reload $u"
      reload_failed+="$u "
    fi
  done
}

# Activate in a transient unit that survives a dropped ssh session.
unit="fleet-switch-$(date +%s)"
since=$(on_host "date +%s")
switch_unit="sudo systemd-run --unit=$unit --collect --wait --pipe --quiet '$system_path/bin/switch-to-configuration'"

run_switch() { # the command that switches, on the host
  if [[ $self == 1 ]]; then
    bash -c "$1" || echo "The switch reported an error (a unit failed); checking (journalctl -u $unit)..." >&2
  else
    # ServerAlive: notice within 45 s that the network is gone instead of hanging
    ssh "${ssh_options[@]}" -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -t "$target" "$1" || {
      echo "The switch reported an error (a unit failed, or ssh dropped); checking the host (journalctl -u $unit)..." >&2
      sleep 5
    }
  fi
}

# Sets outcome: confirmed, not-boot-default, rolled-back, rollback-failed or unknown
confirm_or_roll_back() {
  local dir="$1" deadline healthy=0 warned=0 answer why="" health_error=""
  outcome=unknown
  # The switch may still run when ssh dropped, so wait as long as the guard could need
  deadline=$((SECONDS + switch_max + rollback_after + 900))
  while ((SECONDS < deadline)); do
    answer=$(on_host_fresh "cat $dir/state" 2>/dev/null) || answer=unreachable
    if [[ "$answer" != "$why" ]]; then
      why="$answer"
      echo "== $name: $answer"
    fi
    case "$answer" in
    confirmed | not-boot-default | rolled-back | rollback-failed)
      outcome="$answer"
      return
      ;;
    waiting)
      if [[ "$(on_host_fresh "readlink -f /run/current-system" 2>/dev/null)" != "$system_path" ]]; then
        echo "   the new system did not become active: rolling back"
        on_host_fresh "sudo touch $dir/abort" || true
      elif [[ $healthy == 1 || -z "$health_cmd" ]] || health_error=$(bash -c "$health_cmd" </dev/null 2>&1); then
        healthy=1
        on_host_fresh "sudo touch $dir/confirm" || true
      elif [[ $warned == 0 ]]; then
        warned=1
        echo "   health check failed, trying again until the host rolls back: $health_error"
      fi
      sleep 3
      ;;
    *) sleep 10 ;;
    esac
  done
}

switch_max="${SWITCH_MAX:-1200}"
if [[ "$rollback" == 0 ]]; then
  echo "ROLLBACK=0: no automatic rollback."
  run_switch "sudo nix-env -p /nix/var/nix/profiles/system --set '$system_path' && $switch_unit switch"
else
  # A check that already fails says nothing about this deploy, and would undo a good one
  if [[ -n "$health_cmd" ]] && ! bash -c "$health_cmd" </dev/null; then
    echo "The health check fails before the deploy, so it can't judge the new system: $health_cmd" >&2
    echo "Not switched. Fix that first, or skip the check with HEALTH_CMD=\"\"." >&2
    exit 1
  fi
  guard_dir="/run/fleet-deploy/$unit"
  on_host "sudo mkdir -p $guard_dir && sudo tee $guard_dir/guard.sh >/dev/null && echo switching | sudo tee $guard_dir/state >/dev/null" \
    <"$(dirname "${BASH_SOURCE[0]}")/rollback-guard.sh"
  # The guard starts first; if it can't, nothing is switched
  run_switch "sudo systemd-run --unit=${unit/switch/guard} --collect --quiet '$live/sw/bin/bash' $guard_dir/guard.sh \
      $guard_dir $unit '$live' '$system_path' $rollback_after $switch_max && \
    { $switch_unit test; rc=\$?; sudo touch $guard_dir/switch-ended; exit \$rc; }"
  confirm_or_roll_back "$guard_dir"
  case "$outcome" in
  confirmed) ;;
  not-boot-default)
    echo "$name runs the new system, but it could NOT be made the boot default: a reboot brings the old one back." >&2
    echo "See: journalctl -u ${unit/switch/guard}" >&2
    ;;
  rolled-back)
    echo "ROLLED BACK: $name runs the previous system again ($live)." >&2
    echo "What happened: journalctl -u $unit -u ${unit/switch/guard}, on $name" >&2
    exit 1
    ;;
  *)
    echo "$name: outcome $outcome. Check it by hand (console if ssh is dead). A reboot starts the previous system." >&2
    exit 1
    ;;
  esac
fi

# Verify
retry_failed_reloads "$since"
now=$(on_host "readlink -f /run/current-system")
state=$(on_host "systemctl is-system-running || true")
failed=$(on_host "systemctl --failed --no-legend --plain | awk '{print \$1}'")
echo "== $name: current-system $( [[ "$now" == "$system_path" ]] && echo OK || echo "NOT the new system ($now)" ), state $state"
[[ -z "$failed" ]] || { echo "Failed units:"; echo "$failed" | sed 's/^/  /'; }
[[ -z "$reload_failed" ]] || echo "Failed reloads: $reload_failed"
[[ "$now" == "$system_path" && -z "$failed" && -z "$reload_failed" && "${outcome:-confirmed}" == confirmed ]]
