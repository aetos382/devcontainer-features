#!/usr/bin/env bash
# Negative test: an archive that cannot be downloaded.
#
# install.sh exits with status 1, names the URL that failed, and does not install shellcheck. Covers
# the download failure in src/shellcheck/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=shellcheck/failed_download \
  -v "${PWD}/src/shellcheck:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# install.sh hardcodes its download URL, so the case runs a copy with the URL pointed at a local
# directory. Nothing else in the script is changed.
docker exec "${container}" sh -c 'mkdir -p /tmp/srv
  sed "s#https://github.com/koalaman/shellcheck/releases/download#file:///tmp/srv#" \
    /mnt/f/install.sh > /tmp/patched.sh
  grep -qF "file:///tmp/srv" /tmp/patched.sh' ||
  fail 'the download URL in install.sh was not found.'

status=0
docker exec "${container}" sh /tmp/patched.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'shellcheck: failed to download file:///tmp/srv/' "${stderr_file}" ||
  fail 'the message about the failed download is missing.'
docker exec "${container}" test ! -e /usr/local/bin/shellcheck ||
  fail '/usr/local/bin/shellcheck exists.'
