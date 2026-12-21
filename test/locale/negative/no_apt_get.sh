#!/usr/bin/env bash
# Negative test: the locales package is missing and apt-get is unavailable.
#
# install.sh exits with status 1, says that locales is needed, and configures nothing. Covers the
# dependency handling in src/locale/install.sh. debian:13 lacks the locales package.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=locale/no_apt_get \
  -v "${PWD}/src/locale:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" test ! -d /usr/share/i18n/charmaps ||
  fail 'the image already has the locales package, so install.sh would not need apt-get.'
docker exec "${container}" mv /usr/bin/apt-get /usr/bin/apt-get.disabled

status=0
docker exec -e LOCALE=ja_JP "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "locale: the 'locales' package is required but apt-get is unavailable to install it." "${stderr_file}" ||
  fail 'the message about the locales package is missing.'
grep -qF "locale: install 'locales' yourself, or use a Debian/Ubuntu-based image." "${stderr_file}" ||
  fail 'the hint about the base image is missing.'
docker exec "${container}" test ! -e /etc/profile.d/locale.sh || fail '/etc/profile.d/locale.sh exists.'
