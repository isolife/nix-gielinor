#!/usr/bin/env bash
# ONE-OFF, kept for reference: bifrost left nix-config on 2026-12-23, so $src below no longer exists.
# Build secrets/fairyring.yaml on the Mac (operator key) from bifrost's existing secrets plus two new random values.
# Nothing is printed and no plaintext is written to disk: values go from `sops -d` straight into `sops encrypt` on stdin.
#
#   cd ~/nix-gielinor && NIXCFG=~/nix-config bash scripts/fairyring-secrets.sh
#
# Needs: sops, openssl, the operator age key (~/.config/sops/age/keys.txt), a nix-config checkout.
set -euo pipefail

fleet=$(git rev-parse --show-toplevel)
nixcfg=${NIXCFG:-$HOME/nix-config}
src="$nixcfg/modules/hosts/nixos/bifrost"
out="$fleet/secrets/fairyring.yaml"

[[ -e "$out" ]] && { echo "$out exists; edit it with: sops $out" >&2; exit 1; }
for f in "$src/secrets.yaml" "$src/healthchecks.yaml"; do
  [[ -r "$f" ]] || { echo "missing $f (set NIXCFG to your nix-config checkout)" >&2; exit 1; }
done

get() { sops -d --extract "$1" "$2"; }
# YAML single-quoted scalar: double any single quote
q() { local v=$1; printf "'%s'" "${v//\'/\'\'}"; }

user_password=$(get '["user_password"]' "$src/secrets.yaml")
vps_ipv4=$(get '["vps_ipv4"]' "$src/secrets.yaml")
vps_gateway=$(get '["vps_gateway"]' "$src/secrets.yaml")
cf=$(get '["cloudflare"]["dns_token"]' "$src/secrets.yaml")
hc=$(get '["hc_ping_url"]' "$src/healthchecks.yaml")
server_secret=$(openssl rand -hex 32)
traefik_token=$(openssl rand -hex 32)

for v in user_password vps_ipv4 vps_gateway cf hc; do
  [[ -n "${!v}" ]] || { echo "empty value: $v" >&2; exit 1; }
done

{
  echo "user_password: $(q "$user_password")"
  echo "vps_ipv4: $(q "$vps_ipv4")"
  echo "vps_gateway: $(q "$vps_gateway")"
  echo "hc_ping_url: $(q "$hc")"
  echo "cloudflare:"
  echo "  dns_token: $(q "$cf")"
  echo "pangolin:"
  echo "  server_secret: $(q "$server_secret")"
  echo "  traefik_token: $(q "$traefik_token")"
} | (cd "$fleet" && sops encrypt --filename-override secrets/fairyring.yaml --input-type yaml --output-type yaml /dev/stdin) > "$out.tmp"
mv "$out.tmp" "$out"

echo "wrote $out; keys:"
sops -d "$out" | sed -E 's/:.*/:/'
echo "recipients:"
grep -E '^[[:space:]]+(- )?recipient:' "$out" | sed -E 's/.*recipient: //' | cut -c1-24 || true
