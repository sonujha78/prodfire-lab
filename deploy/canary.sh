#!/usr/bin/env bash
# usage: ./deploy/canary.sh <image>   (10% traffic first, then 100%)
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=${1:?image required}
touch state.env
dc() { docker compose --env-file .env --env-file state.env -f compose.yml "$@"; }

route() {  # usage: route <blue weight> <green weight>
  cat > traefik/active.tmp << YML
http:
  routers:
    api: {entryPoints: [web], rule: "PathPrefix(\`/\`)", service: api}
  services:
    api:
      weighted:
        services: [{name: api-blue, weight: $1}, {name: api-green, weight: $2}]
    api-blue: {loadBalancer: {servers: [{url: "http://api-blue:8000"}]}}
    api-green: {loadBalancer: {servers: [{url: "http://api-green:8000"}]}}
YML
  mv traefik/active.tmp traefik/active.yml
  sleep 3
}
only() { if [ "$1" = blue ]; then route 1 0; else route 0 1; fi; }

# the live color is the one that currently has weight
if grep -qE 'api-blue, weight: 0|api-green:8000' traefik/active.yml && ! grep -qE 'api-green, weight: 0' traefik/active.yml
then OLD=green NEW=blue; else OLD=blue NEW=green; fi
C=${NEW^^}
sed -i "/^${C}_/d" state.env
printf '%s_IMAGE=%s\n%s_VERSION=canary\n' "$C" "$IMAGE" "$C" >> state.env
export "${C}_FAIL_ORDERS=${FAIL_ORDERS:-false}"
dc up -d --wait --wait-timeout 60 "api-$NEW"

if [ "$NEW" = blue ]; then route 10 90; else route 90 10; fi
echo "CANARY: 10% to $NEW, 90% to $OLD"
failed=0
for i in $(seq 100); do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST localhost:8000/orders \
    -H 'Content-Type: application/json' -d '{"item":"canary","quantity":1}' || true)
  [ "$code" = 201 ] || failed=$((failed+1))
done
echo "failed requests: $failed of 100"
if [ "$failed" -gt 0 ]; then
  only "$OLD"; dc stop "api-$NEW"
  echo "ABORTED: all traffic back on $OLD"; exit 1
fi
only "$NEW"
echo "PROMOTED: $NEW has 100%"
