#!/usr/bin/env bash
# Negative test: a required tool is missing and apt-get is unavailable.
#
# install.sh exits with status 1, names what is missing, and installs nothing. Covers the dependency
# handling in src/shellcheck/install.sh. debian:13 lacks curl, so install.sh needs apt-get.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=shellcheck/no_apt_get \
  -v "${PWD}/src/shellcheck:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c '! command -v curl' >/dev/null ||
  fail 'the image already has curl, so install.sh would not need apt-get.'
docker exec "${container}" mv /usr/bin/apt-get /usr/bin/apt-get.disabled

status=0
docker exec "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'shellcheck: the following are required but missing, and apt-get is unavailable to install them: curl' "${stderr_file}" ||
  fail 'the message about the missing tools is missing.'
grep -qF 'shellcheck: install them in your base image, or use a Debian/Ubuntu-based image.' "${stderr_file}" ||
  fail 'the hint about the base image is missing.'
docker exec "${container}" test ! -e /usr/local/bin/shellcheck ||
  fail '/usr/local/bin/shellcheck exists.'
