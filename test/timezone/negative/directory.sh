#!/usr/bin/env bash
# Negative test: a directory under zoneinfo instead of a zone file.
#
# install.sh exits with status 1 and leaves /etc/localtime untouched. Covers the check for a regular
# file in is_valid_zoneinfo in src/timezone/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=timezone/directory \
  -v "${PWD}/src/timezone:/mnt/f:ro" debian:13@sha256:db311a288aef4e4e0a3c2c1de9a948150774c7a16ac449fc117c899faff8902c sleep infinity)"

localtime() {
  docker exec "${container}" sh -c 'readlink /etc/localtime || true'
}
before="$(localtime)"

status=0
docker exec -e TIMEZONE=Asia "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "timezone: timezone 'Asia' is not a valid zoneinfo entry." "${stderr_file}" ||
  fail 'the message about the timezone is missing.'
[ "$(localtime)" = "${before}" ] || fail '/etc/localtime was changed.'
