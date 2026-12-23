#!/usr/bin/env bash
# Checks every Terraform folder. Needs no cloud credentials.
set -euo pipefail

cd "$(dirname "$0")/.."

terraform fmt -check -recursive
scripts/tests/run.sh

while IFS= read -r dir; do
  echo "==> ${dir}"
  terraform -chdir="${dir}" init -backend=false -input=false -no-color >/dev/null
  terraform -chdir="${dir}" validate -no-color
  if [ -d "${dir}/tests" ]; then
    terraform -chdir="${dir}" test -no-color
  fi
  tflint --chdir="${dir}"
done < <(find . -name '*.tf' -not -path '*/.terraform/*' -not -path './.superpowers/*' -exec dirname {} \; | sort -u)

trivy config --quiet --severity HIGH,CRITICAL --exit-code 1 --skip-dirs '**/.terraform' --skip-dirs '.superpowers' .
