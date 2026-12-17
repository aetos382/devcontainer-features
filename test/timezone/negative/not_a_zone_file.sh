#!/usr/bin/env bash
# Negative test: a regular file under zoneinfo that is not a TZif file.
#
# install.sh exits with status 1 and leaves /etc/localtime untouched, rather than linking it to a text
# file. Covers the check of the TZif magic in is_valid_zoneinfo in src/timezone/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=timezone/not_a_zone_file \
  -v "${PWD}/src/timezone:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

localtime() {
  docker exec "${container}" sh -c 'readlink /etc/localtime || true'
}
before="$(localtime)"

status=0
docker exec -e TIMEZONE=zone.tab "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "timezone: timezone 'zone.tab' is not a valid zoneinfo entry." "${stderr_file}" ||
  fail 'the message about the timezone is missing.'
[ "$(localtime)" = "${before}" ] || fail '/etc/localtime was changed.'
