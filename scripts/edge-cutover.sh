#!/bin/bash
# Edge cutover: wizardtower (VM109) takes over 192.168.68.13 from asgard (VM102) and runs newt/Traefik for it.
# Runs ON THE PROXMOX HOST as root, detached (nohup), because asgard's own address changes and a session through asgard dies.
# Everything is done through the QEMU guest agents. Log: /root/edge-cutover.log.   Rollback runs automatically on any failed check.
# Usage: bash edge-cutover.sh            (real run)      bash edge-cutover.sh --check   (read-only preconditions + baseline)
set -u
LOG=/root/edge-cutover.log; exec >>"$LOG" 2>&1
A=102; T=109; OLD=192.168.68.13; NEW=192.168.68.19; VPS=172.245.178.249
TPATH='export PATH=/run/current-system/sw/bin:$PATH'
LOCALN="jellyfin navidrome paperless dawarich audiobookshelf obsidian-ignis kaneo ha hermes bentopdf dnavviknord jellystat seerr qbittorrent prowlarr autobrr nzbget mousehole openspeedtest qui profilarr sonarr radarr lidarr bazarr adguard proxmox proxmenux z2m unifi traefik mealie home airtrail gotify ntfy fgcr bolt-nix ifsmigrering vedlikehold paperless-gpt"
PUBN="jellyfin navidrome paperless dawarich audiobookshelf obsidian-ignis kaneo ha hermes bentopdf dnavviknord"
ts() { date '+%F %T'; }
say() { echo "[$(ts)] $*"; }
gx() { # gx <vmid> <shell snippet>  -> prints stdout, returns remote exit code
  local id=$1; shift
  printf '%s\n' "$*" | qm guest exec $id --pass-stdin 1 --timeout 120 -- /bin/sh 2>&1 | python3 -c "
import sys,json
t=sys.stdin.read(); i=t.find('{')
try: d=json.loads(t[i:])
except Exception: print(t); sys.exit(97)
print(d.get('out-data',''),end=''); e=d.get('err-data','')
if e: print(e,end='',file=sys.stderr)
sys.exit(d.get('exitcode',1))"
}
code() { curl -sk -m 12 -o /dev/null -w '%{http_code}' "$@"; }
snapshot_local() { for h in $LOCALN; do echo "$h $(code --resolve $h.local.isocloud.xyz:443:$1 https://$h.local.isocloud.xyz/)"; done; }
snapshot_public() { for h in $PUBN; do echo "$h $(code --resolve $h.isocloud.xyz:443:$VPS https://$h.isocloud.xyz/)"; done; }

say "=== preconditions"
qm agent $A ping && qm agent $T ping || { say "guest agent missing"; exit 1; }
gx $A "grep -c '$OLD/24' /etc/netplan/50-cloud-init.yaml" | grep -q '^1$' || { say "asgard netplan does not contain $OLD/24 exactly once"; exit 1; }
[ "$(gx $T "$TPATH; systemctl is-active stack-newt")" = inactive ] || { say "tower newt not inactive"; exit 1; }
gx $A "docker ps --format '{{.Names}}' | grep -x -E 'newt|traefik-traefik-1' | sort | tr '\n' ' '" | grep -q 'newt traefik-traefik-1' || { say "asgard newt/traefik not both running"; exit 1; }
ping -c1 -W1 $NEW >/dev/null 2>&1 && { say "$NEW answers: not free"; exit 1; }
snapshot_local 192.168.68.18 > /tmp/edge-expected-local.txt
snapshot_public > /tmp/edge-before-public.txt
say "expected LAN codes (tower direct): $(awk '{print $2}' /tmp/edge-expected-local.txt | sort | uniq -c | tr '\n' ' ')"
say "public baseline (via Pangolin, before): $(awk '{print $1"="$2}' /tmp/edge-before-public.txt | tr '\n' ' ')"
[ "${1:-}" = --check ] && { say "check only: preconditions ok"; exit 0; }

rollback() {
  say "!!! ROLLBACK: $*"
  gx $T "$TPATH; systemctl stop stack-newt; ip addr del $OLD/24 dev ens18" 
  gx $A "cp -p /etc/netplan/50-cloud-init.yaml.pre-edge /etc/netplan/50-cloud-init.yaml && netplan apply"
  sleep 5
  gx $A "docker start traefik-traefik-1 newt"
  sleep 20
  say "rollback state: asgard $(gx $A "ip -br addr show ens18 | awk '{print \$3}'") newt $(gx $A "docker ps --format '{{.Names}}:{{.Status}}' | grep -E 'newt|traefik-traefik' | tr '\n' ' '")"
  snapshot_public > /tmp/edge-after-rb-public.txt; say "public after rollback: $(diff /tmp/edge-before-public.txt /tmp/edge-after-rb-public.txt >/dev/null && echo identical || echo DIFFERENT)"
  exit 2
}

say "=== 1. asgard: stop Traefik and newt, move to $NEW"
gx $A "cp -p /etc/netplan/50-cloud-init.yaml /etc/netplan/50-cloud-init.yaml.pre-edge && printf 'network: {config: disabled}\n' > /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg && docker stop -t 20 newt traefik-traefik-1" || rollback "stop on asgard failed"
gx $A "sed -i 's#$OLD/24#$NEW/24#' /etc/netplan/50-cloud-init.yaml && netplan apply" || rollback "netplan apply failed"
sleep 4
gx $A "ip -br addr show ens18" | grep -q "$NEW" || rollback "asgard did not get $NEW"
gx $A "ip -br addr show ens18" | grep -q "$OLD" && rollback "asgard still has $OLD"
say "asgard now: $(gx $A "ip -br addr show ens18 | awk '{print \$3}'")"

say "=== 2. tower: add $OLD, announce it, start newt"
gx $T "$TPATH; sysctl -w net.ipv4.conf.ens18.arp_notify=1 >/dev/null; ip addr add $OLD/24 dev ens18" || rollback "ip addr add failed"
sleep 2
gx $T "$TPATH; ip -br addr show ens18" | grep -q "$OLD" || rollback "tower lacks $OLD"
gx $T "$TPATH; systemctl start stack-newt" || rollback "newt start failed"

say "=== 3. verify (LAN via $OLD, then public via Pangolin)"
sleep 15
snapshot_local $OLD > /tmp/edge-after-local.txt
if diff /tmp/edge-expected-local.txt /tmp/edge-after-local.txt >/dev/null; then say "LAN: all $(wc -l < /tmp/edge-after-local.txt) names answer as before"; else say "LAN differences:"; diff /tmp/edge-expected-local.txt /tmp/edge-after-local.txt; rollback "LAN codes differ"; fi
ok=0
for i in 1 2 3 4 5 6 7 8; do
  snapshot_public > /tmp/edge-after-public.txt
  if diff /tmp/edge-before-public.txt /tmp/edge-after-public.txt >/dev/null; then ok=1; say "public (via Pangolin -> newt on tower): identical to before after try $i"; break; fi
  sleep 15
done
[ $ok = 1 ] || { say "public differences:"; diff /tmp/edge-before-public.txt /tmp/edge-after-public.txt; rollback "public codes differ after 2 min"; }
say "newt log: $(gx $T "$TPATH; docker logs --tail 3 newt-newt-1 2>&1 | cut -c1-140" | tr '\n' '|')"
say "=== DONE. Asgard is $NEW; Hermes' ssh alias must be changed to it. Persist on tower: .13 address + newt autostart (nix)."
