#!/usr/bin/env bash
# Negative test: install.sh run by an account other than root.
#
# install.sh exits with status 1 and leaves the time zone of the image as it was. Covers the root
# check in src/timezone/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=timezone/non_root_user \
  -v "${PWD}/src/timezone:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

localtime() {
  docker exec "${container}" sh -c 'readlink /etc/localtime || true'
}
before="$(localtime)"
[ "${before}" != /usr/share/zoneinfo/Asia/Tokyo ] ||
  fail 'the image is already set to Asia/Tokyo, so the case cannot tell whether install.sh changed it.'

status=0
docker exec --user 1000 -e TIMEZONE=Asia/Tokyo "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'timezone: install.sh must be run as root.' "${stderr_file}" ||
  fail 'the message about root is missing.'
[ "$(localtime)" = "${before}" ] || fail '/etc/localtime was changed.'
