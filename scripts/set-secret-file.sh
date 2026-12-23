#!/usr/bin/env bash
# Puts files that contain secrets (mail settings, credentials) into an app's secret, keyed by
# file name. Keeps them out of Terraform state. Pass every file each time: the whole secret
# is replaced.
set -euo pipefail

if [ "$#" -lt 3 ]; then
  echo "usage: $0 <namespace> <secret-name> <file> [file...]" >&2
  exit 2
fi

namespace="$1" secret="$2"
shift 2

sources=()
for file in "$@"; do
  if [ ! -f "${file}" ]; then
    echo "${file} does not exist; nothing was changed" >&2
    exit 1
  fi
  sources+=("--from-file=${file}")
done

kubectl create secret generic "${secret}" --namespace "${namespace}" "${sources[@]}" \
  --dry-run=client -o yaml |
  kubectl apply --server-side --force-conflicts -f -

kubectl rollout restart deployment --namespace "${namespace}"
