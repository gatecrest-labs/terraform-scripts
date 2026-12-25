#!/usr/bin/env bash
# Tests the helper scripts against stand-ins for kubectl, docker and git.
set -uo pipefail

scripts="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failed=0

check() { # description, command...
  local what="$1"
  shift
  if "$@"; then echo "ok   ${what}"; else echo "FAIL ${what}"; failed=1; fi
}
exits_with_usage() {
  local out status
  out="$("$@" 2>&1 </dev/null)"
  status=$?
  [ "${status}" -eq 2 ] && [[ "${out}" == *usage:* ]]
}

mkdir "${work}/bin"
for tool in kubectl docker git; do
  cat > "${work}/bin/${tool}" <<STUB
#!/usr/bin/env bash
echo "${tool} \$*" >> "${work}/calls"
case " \$* " in *--from-env-file=/dev/stdin*) cat > "${work}/stdin" ;; esac
case " \$* " in *" apply "*) cat >/dev/null ;; esac
case " \$* " in *" rev-parse "*) echo abc1234 ;; esac
STUB
  chmod +x "${work}/bin/${tool}"
done
export PATH="${work}/bin:${PATH}"

check "build-push needs three arguments" exits_with_usage "${scripts}/build-push.sh" chkhealth main
check "set-secrets needs a key name" exits_with_usage "${scripts}/set-secrets.sh" chkhealth chkhealth-secrets
check "set-tls needs both files" exits_with_usage "${scripts}/set-tls.sh" cert.pem

: > "${work}/calls"
check "unknown app is refused" bash -c '! "$0" nope main registry.example.com/r >/dev/null 2>&1' "${scripts}/build-push.sh"

: > "${work}/calls"
"${scripts}/build-push.sh" chkhealth 0123abc registry.example.com/r >/dev/null 2>&1
check "image is built for amd64" grep -q 'docker build --platform linux/amd64' "${work}/calls"
check "any commit can be built" grep -q 'fetch --quiet --depth 1 origin 0123abc' "${work}/calls"
check "image is tagged with the commit and pushed" grep -q 'docker push registry.example.com/r/chkhealth:abc1234' "${work}/calls"

: > "${work}/calls"
printf 'top secret $value\nsecond\n' | "${scripts}/set-secrets.sh" chkhealth chkhealth-secrets SECRET_KEY CP_API_KEY >/dev/null 2>&1
check "values are passed exactly" diff <(printf 'SECRET_KEY=top secret $value\nCP_API_KEY=second\n') "${work}/stdin"
check "values never appear in arguments" bash -c '! grep -q "top secret" "$0"' "${work}/calls"
check "app is restarted" grep -q 'kubectl rollout restart deployment --namespace chkhealth' "${work}/calls"

: > "${work}/calls"
check "an empty value is refused" bash -c '! printf "\n" | "$0" chkhealth s SECRET_KEY >/dev/null 2>&1' "${scripts}/set-secrets.sh"
check "nothing is written for an empty value" bash -c '! grep -q apply "$0"' "${work}/calls"

printf '#!/usr/bin/env bash\n[ "$1" != push ]\n' > "${work}/bin/docker"
out="$("${scripts}/build-push.sh" chkhealth main us-central1-docker.pkg.dev/p/r 2>&1)"
status=$?
check "a failed push is reported" test "${status}" -ne 0
check "a failed push says how to sign in" grep -q 'gcloud auth configure-docker us-central1-docker.pkg.dev' <<<"${out}"
check "no image line is printed after a failed push" bash -c '! grep -q "Set image" <<<"$0"' "${out}"
out="$("${scripts}/build-push.sh" chkhealth main 123456789012.dkr.ecr.eu-west-1.amazonaws.com/gatecrest 2>&1)"
check "an ECR push says how to sign in" grep -q 'aws ecr get-login-password --region eu-west-1 | docker login --username AWS --password-stdin 123456789012.dkr.ecr.eu-west-1.amazonaws.com' <<<"${out}"
out="$("${scripts}/build-push.sh" chkhealth main exampleacr1a2b.azurecr.io 2>&1)"
check "an Azure push says how to sign in" grep -q 'az acr login --name exampleacr1a2b$' <<<"${out}"

seed="${scripts}/../modules/app/seed.sh"
mkdir -p "${work}/seed" "${work}/vol"
printf 'new' > "${work}/seed/users.json"
: > "${work}/seed/history.db"
sh "${seed}" "${work}/seed" "${work}/vol/.files"
check "files are seeded on an empty disk" diff <(printf 'new') "${work}/vol/.files/users.json"
check "empty seeds are created" test -f "${work}/vol/.files/history.db"
printf 'edited' > "${work}/vol/.files/users.json"
sh "${seed}" "${work}/seed" "${work}/vol/.files"
check "seeding never overwrites" diff <(printf 'edited') "${work}/vol/.files/users.json"

for tool in kubectl docker; do
  printf '#!/usr/bin/env bash\necho "%s $*" >> "%s"\ncase " $* " in *" apply "*) cat >/dev/null ;; esac\n' "${tool}" "${work}/calls" > "${work}/bin/${tool}"
done
check "set-secret-file needs a file" exits_with_usage "${scripts}/set-secret-file.sh" app app-files
: > "${work}/calls"
check "a missing file is refused" bash -c '! "$0" app app-files /nonexistent >/dev/null 2>&1' "${scripts}/set-secret-file.sh"
check "nothing is written for a missing file" bash -c '! grep -q apply "$0"' "${work}/calls"
printf '{}' > "${work}/smtp_config.json"
printf 'x' > "${work}/other.yaml"
: > "${work}/calls"
"${scripts}/set-secret-file.sh" app app-files "${work}/smtp_config.json" "${work}/other.yaml" >/dev/null 2>&1
check "every file goes into one secret" grep -q -- "--from-file=${work}/smtp_config.json --from-file=${work}/other.yaml" "${work}/calls"

link="${scripts}/../modules/app/link.sh"
mkdir -p "${work}/app" "${work}/data"
out="$(sh "${link}" "${work}/data" "file:${work}/app/h.db" "dir:${work}/app/backups" -- echo started "two words")"
check "the real command runs after linking" test "${out}" = "started two words"
printf 'row' > "${work}/app/h.db"
printf 'zip' > "${work}/app/backups/a.zip"
check "writes land on the data folder" bash -c '[ -L "$0/app/h.db" ] && [ "$(cat "$0"/data/.links/*h.db)" = row ] && [ -f "$0"/data/.links/*backups/a.zip ]' "${work}"
rm "${work}/app/h.db" "${work}/app/backups"
sh "${link}" "${work}/data" "file:${work}/app/h.db" "dir:${work}/app/backups" -- true
check "a new container finds the old data" bash -c '[ "$(cat "$0/app/h.db")" = row ] && [ -f "$0/app/backups/a.zip" ]' "${work}"
sh "${link}" "${work}/data" "file:${work}/app/h.db" "dir:${work}/app/backups" -- true
check "linking twice does not nest links" test ! -e "${work}/app/backups/$(ls "${work}/data/.links" | head -1)"

root="${scripts}/.."
for cloud in gcp aws azure; do
  removing="$(sed -n '/^## Removing things/,/^## Troubleshooting/p' "${root}/docs/${cloud}.md")"
  for dir in "${root}"/*/"${cloud}"; do
    app="$(basename "$(dirname "${dir}")")"
    [ -f "${dir}/main.tf" ] && check "the ${cloud} guide says how to remove ${app}" grep -qF -- "-chdir=${app}/${cloud} destroy" <<<"${removing}"
  done
done

# An app is set up the same way on every cloud; only the provider block above "locals" differs.
for cloud in aws azure; do
  for dir in "${root}"/*/"${cloud}"; do
    app="$(basename "$(dirname "${dir}")")"
    [ "${app}" != platform ] && [ -f "${dir}/main.tf" ] || continue
    check "${app} is set up the same on ${cloud} as on gcp" diff \
      <(sed -n '/^locals {/,$p' "${root}/${app}/gcp/main.tf") <(sed -n '/^locals {/,$p' "${dir}/main.tf")
    check "${app} has the same outputs on ${cloud}" diff "${root}/${app}/gcp/outputs.tf" "${dir}/outputs.tf"
  done
done

start="${scripts}/../4tanalyst/gcp/start.sh"
mkdir -p "${work}/creds"
printf 'token: one' > "${work}/creds/secret"
export CREDS_SOURCE="${work}/creds/secret" CREDENTIALS_FILE="${work}/creds/copy"
out="$(sh "${start}" echo started)"
check "4tanalyst copies its credentials, then starts" test "${out}" = started -a "$(cat "${work}/creds/copy")" = "token: one"
check "only its owner can read them" test "$(ls -l "${work}/creds/copy" | cut -c1-10)" = "-rw-------"
printf 'token: edited in the admin page' > "${work}/creds/copy"
sh "${start}" true
check "edits made in the app survive a restart" grep -q edited "${work}/creds/copy"
printf 'token: two' > "${work}/creds/secret"
sh "${start}" true
check "a changed secret replaces the copy" test "$(cat "${work}/creds/copy")" = "token: two"
unset CREDS_SOURCE CREDENTIALS_FILE

# An app can have its own Dockerfile here when its repository has no production one.
mkdir -p "${work}/tree/scripts" "${work}/tree/own" "${work}/repo"
cp "${scripts}/build-push.sh" "${work}/tree/scripts/"
git -C "${work}/repo" init -q && git -C "${work}/repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m x
printf 'own=%s\nplain=%s\n' "${work}/repo" "${work}/repo" > "${work}/tree/scripts/apps.env"
touch "${work}/tree/own/Dockerfile"
: > "${work}/calls"
"${work}/tree/scripts/build-push.sh" own HEAD registry.invalid/r >/dev/null 2>&1
check "the app's Dockerfile in this repo is used" grep -q -- "--file ${work}/tree/scripts/../own/Dockerfile" "${work}/calls"
: > "${work}/calls"
"${work}/tree/scripts/build-push.sh" plain HEAD registry.invalid/r >/dev/null 2>&1
check "otherwise the repository's own is used" bash -c 'grep -q "^docker build" "$0" && ! grep -q -- --file "$0"' "${work}/calls"

for dir in "${root}"/*/gcp "${root}"/*/aws "${root}"/*/azure; do
  app="$(basename "$(dirname "${dir}")")"
  [ -f "${dir}/main.tf" ] && [ "${app}" != platform ] &&
    check "${app} lets you change its CPU and memory" grep -qE '^ +resources += var\.resources$' "${dir}/main.tf"
done

exit "${failed}"
