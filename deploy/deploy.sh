#!/usr/bin/env bash
# usage: ./deploy/deploy.sh <image>
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=${1:?image required}
touch state.env
dc() { docker compose --env-file .env --env-file state.env -f compose.yml "$@"; }

switch() {
  printf 'http:\n  routers:\n    api:\n      entryPoints: [web]\n      rule: "PathPrefix(`/`)"\n      service: api\n  services:\n    api:\n      loadBalancer:\n        servers:\n          - url: "http://api-%s:8000"\n' "$1" > traefik/active.tmp
  mv traefik/active.tmp traefik/active.yml
  sleep 3
}

if grep -qE 'api-blue, weight: 0|api-green:8000' traefik/active.yml && ! grep -qE 'api-green, weight: 0' traefik/active.yml
then OLD=green NEW=blue; else OLD=blue NEW=green; fi
C=${NEW^^}
sed -i "/^${C}_/d" state.env
printf '%s_IMAGE=%s\n%s_VERSION=%s\n' "$C" "$IMAGE" "$C" "${IMAGE##*:}" >> state.env
export "${C}_BROKEN=${BROKEN:-false}" "${C}_FAIL_ORDERS=${FAIL_ORDERS:-false}"

echo "Deploying $IMAGE to $NEW (live: $OLD)"
if ! dc up -d --wait --wait-timeout 60 "api-$NEW"; then
  dc stop "api-$NEW"
  echo "FAILED health check. Traffic stays on $OLD."; exit 1
fi

switch "$NEW"
for i in $(seq 10); do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST localhost:8000/orders \
    -H 'Content-Type: application/json' -d '{"item":"smoke","quantity":1}' || true)
  if [ "$code" != 201 ]; then
    switch "$OLD"
    dc stop "api-$NEW"
    echo "Smoke test got $code. ROLLED BACK to $OLD."; exit 1
  fi
done
echo "SUCCESS: $NEW is live."
