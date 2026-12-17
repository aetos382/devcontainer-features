#!/usr/bin/env bash
# Negative test: a locale that already includes the .UTF-8 suffix.
#
# install.sh exits with status 1, says that the suffix is appended automatically, and configures
# nothing. Covers the explicit check of the suffix in src/locale/install.sh: SUPPORTED lists some
# locales under names with the suffix, so the lookup alone could accept such a value.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=locale/utf8_suffix \
  -v "${PWD}/src/locale:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

status=0
docker exec -e LOCALE=ja_JP.UTF-8 "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "locale: 'ja_JP.UTF-8' must not include the '.UTF-8' suffix; it is appended automatically." "${stderr_file}" ||
  fail 'the message about the suffix is missing.'
# The locales package creates the file, so only the setting is checked.
docker exec "${container}" sh -c '[ ! -e /etc/default/locale ] || ! grep -q "^LANG=" /etc/default/locale' ||
  fail 'LANG was set in /etc/default/locale.'
docker exec "${container}" test ! -e /etc/profile.d/locale.sh || fail '/etc/profile.d/locale.sh exists.'
