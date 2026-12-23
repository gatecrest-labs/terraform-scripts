#!/usr/bin/env bash
# Makes a self-signed wildcard certificate for TESTING. Use your own CA for real use.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <domain>   e.g. $0 example.internal" >&2
  exit 2
fi

domain="$1"
out="$(cd "$(dirname "$0")/.." && pwd)/certs"
mkdir -p "${out}"
umask 077
openssl req -x509 -newkey rsa:4096 -sha256 -nodes -days 90 \
  -keyout "${out}/tls.key" -out "${out}/tls.crt" \
  -subj "/CN=*.${domain}" \
  -addext "subjectAltName=DNS:*.${domain},DNS:${domain}"
echo "Wrote ${out}/tls.crt and ${out}/tls.key"
