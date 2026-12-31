#!/usr/bin/env bash
# Runs ON the host being deployed, as root in its own systemd unit. Started by deploy.sh; not meant to be run by hand.
#
#   rollback-guard.sh <state dir> <switch unit> <old system> <new system> <seconds to confirm> <max seconds for the switch>
#
# deploy.sh activates the new system with `switch-to-configuration test`, so the boot default stays the old system. This guard
# waits for the switch to end, then for deploy.sh to come back over a NEW connection and create <state dir>/confirm:
#   confirmed in time   the new system becomes the boot default
#   not confirmed       the old system is activated again
#   host reboots first  it boots the old system, because the default was never changed
# Only this script decides, so a late confirm can't race a rollback. Progress is in <state dir>/state and in the journal.
set -u
dir=$1 unit=$2 old=$3 new=$4 window=$5 switch_max=$6
export PATH="$old/sw/bin" # not /run/current-system: that moves during the switch

state() {
  echo "$1" >"$dir/state.tmp"
  mv "$dir/state.tmp" "$dir/state"
  echo "rollback guard: $1"
}

rollback() {
  state rolling-back
  systemctl stop "$unit.service" 2>/dev/null # a switch that hangs holds the lock
  # Its hanging reloads (a stack's `compose up`) live on in systemd and would block the rollback before it reaches the firewall.
  # Only the reload command is killed, not the unit: the stack's containers keep running.
  local try u
  for u in $(systemctl list-units --state=reloading --plain --no-legend | cut -d' ' -f1); do
    echo "rollback guard: ending the hanging reload of $u"
    systemctl kill --kill-whom=control "$u"
  done
  for try in 1 2 3; do
    # Exit code 4 only means some unit failed; what counts is which system is active.
    "$old/bin/switch-to-configuration" test || echo "rollback guard: attempt $try exited with $?"
    if [ "$(readlink -f /run/current-system)" = "$old" ]; then
      state rolled-back
      exit 0
    fi
    sleep 5
  done
  state rollback-failed
  exit 1
}

running() { systemctl is-active --quiet "$unit.service"; }

# The switch unit starts right after this one. If it never does, the rollback below changes nothing.
for _ in $(seq 30); do
  if running || [ -e "$dir/switch-ended" ]; then
    break
  fi
  sleep 1
done
SECONDS=0
while running; do
  if [ "$SECONDS" -ge "$switch_max" ]; then
    echo "rollback guard: the switch still runs after $switch_max s"
    rollback
  fi
  sleep 1
done

state waiting
SECONDS=0
while [ "$SECONDS" -lt "$window" ]; do
  if [ -e "$dir/abort" ]; then
    rollback
  fi
  if [ -e "$dir/confirm" ]; then
    if nix-env -p /nix/var/nix/profiles/system --set "$new" && "$new/bin/switch-to-configuration" boot; then
      state confirmed
      exit 0
    fi
    state not-boot-default
    exit 1
  fi
  sleep 1
done
echo "rollback guard: no confirmation within $window s"
rollback
