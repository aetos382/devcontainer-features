#!/usr/bin/env bash
# Negative test: a version whose first line is a valid version, followed by a newline and more.
#
# install.sh exits with status 1 and installs nothing. Covers the check of the characters of the
# version in src/codex/install.sh: the format check further down uses grep, which would accept the
# value on its first line.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/version_with_newline \
  -v "${PWD}/src/codex:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

status=0
docker exec -e _REMOTE_USER=root -e VERSION=$'0.180.0\nfoo' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "codex: invalid version '0.180.0" "${stderr_file}" ||
  fail 'the message about the version is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
