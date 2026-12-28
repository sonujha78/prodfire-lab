#!/usr/bin/env bash
cd "$(dirname "$0")"
CERT=$(ls -t traefik/certs/*.crt 2>/dev/null | head -1)
if [ -n "$CERT" ] && openssl x509 -checkend $((14*86400)) -noout -in "$CERT" >/dev/null; then
  echo "certificate still valid"
else
  ./renew_cert.sh 90 && echo "certificate renewed"
fi
