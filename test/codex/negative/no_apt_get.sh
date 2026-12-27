#!/usr/bin/env bash
# Negative test: a dependency is missing and apt-get is unavailable.
#
# install.sh exits with status 1, says so, and installs nothing. Covers the dependency handling in
# src/codex/install.sh. debian:13 lacks curl, so install.sh needs apt-get.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/no_apt_get \
  -v "${PWD}/src/codex:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c '! command -v curl' >/dev/null ||
  fail 'the image already has curl, so install.sh does not need apt-get.'
docker exec "${container}" mv /usr/bin/apt-get /usr/bin/apt-get.disabled

status=0
docker exec -e _REMOTE_USER=root "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'codex: a dependency has to be installed, but apt-get is not available. Use a Debian- or Ubuntu-based image.' "${stderr_file}" ||
  fail 'the message about apt-get is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
