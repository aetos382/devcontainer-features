#!/usr/bin/env bash
# Negative test: required tools are missing and apt-get is unavailable.
#
# install.sh exits with status 1, names what is missing, and installs nothing. Covers the dependency
# handling in src/claude-code/install.sh. debian:13 lacks curl and gpg, so install.sh needs apt-get.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/no_apt_get \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c '! command -v curl && ! command -v gpg' >/dev/null ||
  fail 'the image already has curl or gpg, so the expected list of missing tools does not hold.'
docker exec "${container}" mv /usr/bin/apt-get /usr/bin/apt-get.disabled

status=0
docker exec -e _REMOTE_USER=root "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'claude-code: the following are required but missing, and apt-get is unavailable to install them: curl ca-certificates gnupg' "${stderr_file}" ||
  fail 'the message about the missing tools is missing.'
grep -qF 'claude-code: install them in your base image, or use a Debian/Ubuntu-based image.' "${stderr_file}" ||
  fail 'the hint about the base image is missing.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
