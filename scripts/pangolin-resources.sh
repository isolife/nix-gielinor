#!/usr/bin/env bash
# Run on ops (needs /run/secrets/pangolin_api_key). Recreate the 12 public + 3 private Pangolin resources on fairyring (org isolab) with bifrost's settings.
# Idempotent: skips anything whose full domain / alias already exists.
set -euo pipefail
pgrep -f "13003:127.0.0.1:3003" >/dev/null || ssh -fN -o ExitOnForwardFailure=yes -L 127.0.0.1:13003:127.0.0.1:3003 fairyring
H="Authorization: Bearer $(cat /run/secrets/pangolin_api_key)"
B=http://127.0.0.1:13003/v1
api() { local m=$1 p=$2; shift 2; curl -sS -X "$m" -H "$H" -H "Content-Type: application/json" "$B$p" "$@"; }
ok() { jq -e '.success == true' >/dev/null <<<"$1" || { echo "FAILED: $(jq -c '{message,status}' <<<"$1")"; exit 1; }; }

ORG=isolab; DOMAIN=domain1; SITE=1; IP=192.168.68.13
ADMIN=$(api GET /org/$ORG/roles | jq -r '.data.roles[] | select(.isAdmin==true) | .roleId')
echo "admin roleId=$ADMIN"
existing=$(api GET "/org/$ORG/resources?pageSize=100" | jq -r '.data.resources[].fullDomain')

# id = Pocket ID (D21): Pangolin login OFF for it (the passkey is the auth; a Pangolin login in front of the IdP would
# loop). ha = OFF too: HA logs in with Pocket ID itself (hass-oidc-auth), and its phone app breaks when Pangolin's login
# sends it to another domain. Both still get the Norway-only DROP rule below like every resource.
for n in bentopdf dawarich dnavviknord ha hermes id jellyfin kaneo navidrome obsidian-ignis paperless runelite; do
  fd=$n.isocloud.xyz
  if grep -qx "$fd" <<<"$existing"; then echo "skip $fd (exists)"; continue; fi
  r=$(api PUT /org/$ORG/resource -d "$(jq -nc --arg n "$n" --arg d $DOMAIN '{name:$n, subdomain:$n, domainId:$d, mode:"http"}')"); ok "$r"
  id=$(jq -r '.data.resourceId' <<<"$r")
  hh=$fd; [[ $n == dawarich ]] && hh=""
  sso=true; [[ $n == id || $n == ha ]] && sso=false
  r=$(api POST /resource/$id -d "$(jq -nc --arg t "$fd" --arg h "$hh" --argjson sso $sso '{sso:$sso, tlsServerName:$t, setHostHeader:(if $h=="" then null else $h end)}')"); ok "$r"
  r=$(api PUT /resource/$id/target -d "$(jq -nc --arg ip $IP --argjson s $SITE '{siteId:$s, ip:$ip, port:443, method:"https"}')"); ok "$r"
  echo "created $fd (id $id)"
done

# Access rules, all public resources: drop anything not from Norway (priority 1, before any Accept rule). Second layer
# behind the nftables geoblock; needs the GeoIP database (_geoip.nix). Everything else falls through to the login.
for rid in $(api GET "/org/$ORG/resources?pageSize=100" | jq -r '.data.resources[].resourceId'); do
  if ! api GET /resource/$rid/rules | jq -e '.data.rules[]? | select(.match=="COUNTRY_IS_NOT" and .value=="NO")' >/dev/null; then
    r=$(api PUT /resource/$rid/rule -d '{"action":"DROP","match":"COUNTRY_IS_NOT","value":"NO","priority":1,"enabled":true}'); ok "$r"
    echo "rule $rid: DROP country is not NO"
  fi
  r=$(api POST /resource/$rid -d '{"applyRules":true}'); ok "$r"
done

# Access rules for ha: API and token refresh skip the Pangolin login. Redundant while that login is off (above); kept so the
# HA app's background calls keep working if it is ever turned on again.
HA_ID=$(api GET "/org/$ORG/resources?pageSize=100" | jq -r '.data.resources[] | select(.fullDomain=="ha.isocloud.xyz") | .resourceId')
rules=$(api GET /resource/$HA_ID/rules | jq -r '.data.rules[]?.value')
prio=10
for path in "/api/*" "/auth/token"; do
  if ! grep -qxF "$path" <<<"$rules"; then
    r=$(api PUT /resource/$HA_ID/rule -d "$(jq -nc --arg v "$path" --argjson p $prio '{action:"ACCEPT", match:"PATH", value:$v, priority:$p, enabled:true}')"); ok "$r"
    echo "rule ha: ACCEPT $path"
  fi
  prio=$((prio + 10))
done
r=$(api POST /resource/$HA_ID -d '{"applyRules":true}'); ok "$r"

existing_alias=$(api GET /org/$ORG/site-resources | jq -r '.data.siteResources[].alias')
for pair in haos:ha bentopdf:bentopdf paperless:paperless; do
  name=${pair%%:*}; alias=${pair#*:}.local.isocloud.xyz
  if grep -qx "$alias" <<<"$existing_alias"; then echo "skip $alias (exists)"; continue; fi
  r=$(api PUT /org/$ORG/site-resource -d "$(jq -nc --arg n "$name" --arg a "$alias" --arg ip $IP --argjson s $SITE --argjson role "$ADMIN" \
    '{name:$n, mode:"host", siteIds:[$s], destination:$ip, alias:$a, tcpPortRangeString:"*", udpPortRangeString:"*", disableIcmp:false, userIds:[], roleIds:[$role], clientIds:[]}')"); ok "$r"
  echo "created private $alias (id $(jq -r '.data.siteResourceId' <<<"$r"))"
done

echo "== verify public"
for rid in $(api GET "/org/$ORG/resources?pageSize=100" | jq -r '.data.resources[].resourceId'); do
  printf '%s\t%s\n' "$(api GET /resource/$rid | jq -r '.data | "\(.fullDomain)\tsso=\(.sso)\trules=\(.applyRules)"')" \
    "$(api GET /resource/$rid/rules | jq -r '[.data.rules[] | "\(.priority):\(.action) \(.match) \(.value)"] | join(", ")')"
done | sort
echo "== verify private"
api GET /org/$ORG/site-resources | jq -r '.data.siteResources[] | [.name, .alias, .destination, .mode, .tcpPortRangeString, .udpPortRangeString] | @tsv'
