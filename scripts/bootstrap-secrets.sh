#!/usr/bin/env bash
# Create or edit secrets/<host>.yaml, encrypted for your age key and the host's SSH host key.
# Adapted from dreamsofcode-io/nixos-vps scripts/bootstrap-secrets.sh (MIT).
#
#   bootstrap-secrets.sh <host> [user@target]
# Needs: age, ssh-to-age, sops (nix develop, or the just recipe). The host must be reachable
# over SSH, because its age recipient comes from /etc/ssh/ssh_host_ed25519_key.pub.
set -euo pipefail

host="${1:?usage: bootstrap-secrets.sh <host> [user@target]}"
target="${2:-}"
[[ -n "$target" ]] || target="iso@$host"
key_file="${SOPS_AGE_KEY_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/sops/age/keys.txt}"
[[ "$host" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]] || { echo "Invalid host name" >&2; exit 1; }
secrets_file="secrets/$host.yaml"

ssh_options=()
[[ -z "${NIX_SSHOPTS:-}" ]] || read -r -a ssh_options <<<"$NIX_SSHOPTS"

# Fetched over authenticated SSH rather than a blind ssh-keyscan.
host_recipient=$(ssh "${ssh_options[@]}" "$target" 'cat /etc/ssh/ssh_host_ed25519_key.pub' | ssh-to-age)

umask 077
if [[ ! -e "$key_file" ]]; then
  mkdir -p "$(dirname "$key_file")"
  age-keygen -o "$key_file"
  echo "Created your age key at $key_file. Back it up: without it these secrets cannot be edited."
fi
my_recipient=$(age-keygen -y "$key_file")
export SOPS_AGE_KEY_FILE="$key_file"
mkdir -p secrets

# Extra public recipients (a recovery key whose private half lives only in 1Password, a second
# machine's key). Public keys, so they are committed; see secrets/recipients.txt.
recipients="$my_recipient,$host_recipient"
if [[ -f secrets/recipients.txt ]]; then
  extra=$(grep -v -E '^[[:space:]]*(#|$)' secrets/recipients.txt | paste -sd, -)
  [[ -z "$extra" ]] || recipients="$recipients,$extra"
fi

if [[ ! -e "$secrets_file" ]]; then
  printf '{}\n' | sops --encrypt --input-type yaml --output-type yaml \
    --age "$recipients" --filename-override "$secrets_file" \
    --output "$secrets_file" /dev/stdin
fi

echo "Add secrets as YAML. A stack's dotenv goes under stacks.<name>.env as a block scalar."
# An existing file keeps its recipients; this never rekeys silently.
status=0
sops "$secrets_file" || status=$?
# sops exits 200 when the editor closes without changes
if [[ "$status" != 0 && "$status" != 200 ]]; then
  exit "$status"
fi
echo "Saved $secrets_file. git add it before deploying: flakes only see tracked files."
