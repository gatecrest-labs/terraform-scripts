#!/usr/bin/env bash
# Creates or replaces an app's secret. Values are prompted for, so they never appear in your
# shell history, process list or Terraform state. Enter every key each time: the whole secret
# is replaced.
set -euo pipefail

if [ "$#" -lt 3 ]; then
  echo "usage: $0 <namespace> <secret-name> <KEY> [KEY...]" >&2
  exit 2
fi

namespace="$1" secret="$2"
shift 2

entries=""
for key in "$@"; do
  printf '%s: ' "${key}" >&2
  IFS= read -rs value || true
  printf '\n' >&2
  if [ -z "${value}" ]; then
    echo "${key} is empty; nothing was changed" >&2
    exit 1
  fi
  entries+="${key}=${value}"$'\n'
done

printf '%s' "${entries}" |
  kubectl create secret generic "${secret}" --namespace "${namespace}" \
    --from-env-file=/dev/stdin --dry-run=client -o yaml |
  kubectl apply --server-side --force-conflicts -f -

kubectl rollout restart deployment --namespace "${namespace}"
