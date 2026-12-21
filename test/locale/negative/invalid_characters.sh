#!/usr/bin/env bash
# Negative test: a locale with a character that no locale name contains, here a newline followed by
# a real locale.
#
# install.sh exits with status 1 before it installs the locales package, and configures nothing.
# Covers the check of the characters in src/locale/install.sh: without it, grep would take the two
# lines as two patterns, the second would match, and the value would reach /etc/locale.gen.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=locale/invalid_characters \
  -v "${PWD}/src/locale:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# The case relies on install.sh having the locales package to install, which it must not do.
docker exec "${container}" test ! -d /usr/share/i18n/charmaps ||
  fail 'the image already has the locales package, so the case cannot tell whether install.sh installs it.'

status=0
docker exec -e LOCALE=$'bogus\nen_US' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "locale: invalid locale 'bogus" "${stderr_file}" ||
  fail 'the message about the characters is missing.'
docker exec "${container}" test ! -d /usr/share/i18n/charmaps ||
  fail 'install.sh installed the locales package.'
docker exec "${container}" test ! -e /etc/profile.d/locale.sh || fail '/etc/profile.d/locale.sh exists.'
