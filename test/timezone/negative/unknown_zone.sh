#!/usr/bin/env bash
# Negative test: a name that matches no zoneinfo entry.
#
# install.sh exits with status 1 and leaves /etc/localtime untouched. Covers the second call of
# is_valid_zoneinfo in src/timezone/install.sh, after tzdata was installed to look for the entry.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=timezone/unknown_zone \
  -v "${PWD}/src/timezone:/mnt/f:ro" debian:13@sha256:db311a288aef4e4e0a3c2c1de9a948150774c7a16ac449fc117c899faff8902c sleep infinity)"

localtime() {
  docker exec "${container}" sh -c 'readlink /etc/localtime || true'
}
before="$(localtime)"

status=0
docker exec -e TIMEZONE=Bogus/Zone "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "timezone: timezone 'Bogus/Zone' is not a valid zoneinfo entry." "${stderr_file}" ||
  fail 'the message about the timezone is missing.'
[ "$(localtime)" = "${before}" ] || fail '/etc/localtime was changed.'
