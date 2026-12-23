#!/usr/bin/env bash
# Loads your certificate into the cluster. Kept out of Terraform so the private key
# never reaches Terraform state.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <certificate-file> <private-key-file>" >&2
  exit 2
fi

kubectl create secret tls gatecrest-tls --namespace traefik \
  --cert="$1" --key="$2" --dry-run=client -o yaml | kubectl apply --server-side --force-conflicts -f -
