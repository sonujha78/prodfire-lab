#!/usr/bin/env bash
# usage: ./deploy/renew_cert.sh <days>
set -euo pipefail
cd "$(dirname "$0")/traefik"
mkdir -p certs
N=$(date +%s)
openssl req -x509 -newkey rsa:2048 -nodes -days "${1:?days required}" -subj /CN=localhost \
  -addext "subjectAltName=DNS:localhost,DNS:traefik" \
  -keyout "certs/$N.key" -out "certs/$N.crt" 2>/dev/null
cat > tls.tmp << 'YML'
http:
  routers:
    api-tls: {entryPoints: [websecure], rule: "PathPrefix(`/`)", service: api, tls: {}}
tls:
  certificates:
    - {certFile: /etc/traefik/dynamic/certs/N.crt, keyFile: /etc/traefik/dynamic/certs/N.key}
YML
sed "s/N\.\(crt\|key\)/$N.\1/g" tls.tmp > tls.yml
rm tls.tmp
