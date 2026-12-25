#!/usr/bin/env bash
# Builds an app's container image from its repository and pushes it to your registry.
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "usage: $0 <app> <git tag, branch or commit> <registry-url>   e.g. $0 chkhealth main us-central1-docker.pkg.dev/my-project/gatecrest" >&2
  exit 2
fi

app="$1" ref="$2" registry="${3%/}"
repo="$(sed -n "s|^${app}=||p" "$(dirname "$0")/apps.env")"
if [ -z "${repo}" ]; then
  echo "unknown app '${app}'; see scripts/apps.env" >&2
  exit 1
fi

# A fresh folder every time, so nothing from your own checkout ends up in the image.
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
git init --quiet "${work}/src"
git -C "${work}/src" remote add origin "${repo}"
git -C "${work}/src" fetch --quiet --depth 1 origin "${ref}" 2>/dev/null ||
  { echo "cannot fetch '${ref}' from ${repo}" >&2; exit 1; }
git -C "${work}/src" checkout --quiet FETCH_HEAD

# Tagged by commit, so a rebuilt branch gives a new tag and Kubernetes pulls it.
image="${registry}/${app}:$(git -C "${work}/src" rev-parse --short HEAD)"
dockerfile="$(dirname "$0")/../${app}/Dockerfile"
build=(docker build --platform linux/amd64 --tag "${image}")
if [ -f "${dockerfile}" ]; then
  build+=(--file "${dockerfile}")
fi
"${build[@]}" "${work}/src"
if ! docker push "${image}"; then
  echo >&2
  echo "The image was built but NOT pushed. If the error above says Unauthenticated, sign Docker in" >&2
  host="${registry%%/*}"
  case "${host}" in
    *.dkr.ecr.*.amazonaws.com)
      region="${host#*.dkr.ecr.}"
      region="${region%.amazonaws.com}"
      login="aws ecr get-login-password --region ${region} | docker login --username AWS --password-stdin ${host}"
      echo "If it says the tag already exists, this commit was pushed before; use the image line below." >&2
      echo "  image = \"${image}\"" >&2
      ;;
    *.azurecr.io) login="az acr login --name ${host%.azurecr.io}" ;;
    *) login="gcloud auth configure-docker ${host}" ;;
  esac
  echo "and run this again:  ${login}" >&2
  exit 1
fi
echo "Set image = \"${image}\""
