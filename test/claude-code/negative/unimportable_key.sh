#!/usr/bin/env bash
# Negative test: the signing key downloads, but gpg cannot import it.
#
# install.sh exits with status 1, names the URL of the key, and does not install claude. Covers the
# check of the key import in src/claude-code/install.sh. The key is a file that holds no OpenPGP
# data; the manifest and its signature only have to exist, since the import comes first.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/unimportable_key \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive \
  apt-get install -y -qq --no-install-recommends curl gnupg ca-certificates' >/dev/null
# install.sh hardcodes its endpoints, so the case runs a copy with the URLs pointed at a local
# directory. Nothing else in the script is changed unless the case says so.
docker exec -i "${container}" sh -eu <<'EOS'
mkdir -p /tmp/srv/9.9.9
sed -e 's#https://downloads.claude.ai/claude-code-releases#file:///tmp/srv#' \
  -e 's#https://downloads.claude.ai/keys/claude-code.asc#file:///tmp/srv/claude-code.asc#' \
  /mnt/f/install.sh > /tmp/patched.sh
grep -qF "'file:///tmp/srv'" /tmp/patched.sh
grep -qF "'file:///tmp/srv/claude-code.asc'" /tmp/patched.sh
echo '{}' > /tmp/srv/9.9.9/manifest.json
echo 'not a signature' > /tmp/srv/9.9.9/manifest.json.sig
echo 'not a key' > /tmp/srv/claude-code.asc
EOS

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 "${container}" sh /tmp/patched.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'claude-code: could not import the release signing key downloaded from file:///tmp/srv/claude-code.asc' "${stderr_file}" ||
  fail 'the message about the key is missing.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
