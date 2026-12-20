#!/usr/bin/env bash
# Negative test: a locale that does not exist.
#
# install.sh exits with status 1, names the value, and configures nothing. Covers the lookup in
# /usr/share/i18n/SUPPORTED in src/locale/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=locale/unknown_locale \
  -v "${PWD}/src/locale:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

status=0
docker exec -e LOCALE=xx_XX "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "locale: 'xx_XX' is not a supported UTF-8 locale (checked /usr/share/i18n/SUPPORTED for 'xx_XX.UTF-8 UTF-8' and 'xx_XX UTF-8')." "${stderr_file}" ||
  fail 'the message about the locale is missing.'
# The locales package creates the file, so only the setting is checked.
docker exec "${container}" sh -c '[ ! -e /etc/default/locale ] || ! grep -q "^LANG=" /etc/default/locale' ||
  fail 'LANG was set in /etc/default/locale.'
docker exec "${container}" test ! -e /etc/profile.d/locale.sh || fail '/etc/profile.d/locale.sh exists.'
