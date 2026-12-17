#!/usr/bin/env bash
# Negative test: a version that does not exist.
#
# install.sh exits with status 1, names the manifest it tried and the version, and does not install
# claude. Covers the download of the manifest in src/claude-code/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/missing_release \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# install.sh hardcodes its endpoints, so the case runs a copy with the URLs pointed at a local
# directory. Nothing else in the script is changed unless the case says so.
docker exec -i "${container}" sh -eu <<'EOS'
mkdir -p /tmp/srv/9.9.9
sed -e 's#https://downloads.claude.ai/claude-code-releases#file:///tmp/srv#' \
  -e 's#https://downloads.claude.ai/keys/claude-code.asc#file:///tmp/srv/claude-code.asc#' \
  /mnt/f/install.sh > /tmp/patched.sh
grep -qF "'file:///tmp/srv'" /tmp/patched.sh
grep -qF "'file:///tmp/srv/claude-code.asc'" /tmp/patched.sh
EOS

status=0
docker exec -e _REMOTE_USER=root -e VERSION=99.99.99 "${container}" sh /tmp/patched.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "claude-code: failed to download the release manifest from file:///tmp/srv/99.99.99/manifest.json (see curl's message above)." "${stderr_file}" ||
  fail 'the message about the manifest is missing.'
grep -qF "claude-code: if that was a 404, version '99.99.99' does not exist." "${stderr_file}" ||
  fail 'the hint about the version is missing.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
