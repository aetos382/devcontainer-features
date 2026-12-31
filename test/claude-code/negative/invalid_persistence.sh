#!/usr/bin/env bash
# Negative test: a persistence value other than true or false.
#
# install.sh exits with status 1 before it installs or downloads anything, and does not install
# claude. Covers the check of the persistence option in src/claude-code/install.sh: without it,
# "True" would be taken as false.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/invalid_persistence \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:db311a288aef4e4e0a3c2c1de9a948150774c7a16ac449fc117c899faff8902c sleep infinity)"

status=0
docker exec -e _REMOTE_USER=root -e PERSISTENCE=True "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "claude-code: invalid persistence 'True'; expected true or false." "${stderr_file}" ||
  fail 'the message about persistence is missing.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
docker exec "${container}" test ! -e /usr/local/share/claude-code ||
  fail '/usr/local/share/claude-code exists.'
