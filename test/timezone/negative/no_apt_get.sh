#!/usr/bin/env bash
# Negative test: the tzdata package is missing and apt-get is unavailable.
#
# install.sh exits with status 1, says that tzdata is needed, and leaves the time zone of the image
# as it was. Covers the dependency handling in src/timezone/install.sh. ubuntu:24.04 lacks tzdata.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=timezone/no_apt_get \
  -v "${PWD}/src/timezone:/mnt/f:ro" ubuntu:24.04@sha256:534baea6a22c03a63003dbc8dbe78fe34bc0d7e595d9a9dc9834884ff530eb55 sleep infinity)"

docker exec "${container}" test ! -e /usr/share/zoneinfo/Asia/Tokyo ||
  fail 'the image already has tzdata, so install.sh would not need apt-get.'
docker exec "${container}" mv /usr/bin/apt-get /usr/bin/apt-get.disabled

localtime() {
  docker exec "${container}" sh -c 'readlink /etc/localtime || true'
}
before="$(localtime)"

status=0
docker exec -e TIMEZONE=Asia/Tokyo "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "timezone: the 'tzdata' package is required but apt-get is unavailable to install it." "${stderr_file}" ||
  fail 'the message about the tzdata package is missing.'
grep -qF "timezone: install 'tzdata' yourself, or use a Debian/Ubuntu-based image." "${stderr_file}" ||
  fail 'the hint about the base image is missing.'
[ "$(localtime)" = "${before}" ] || fail '/etc/localtime was changed.'
