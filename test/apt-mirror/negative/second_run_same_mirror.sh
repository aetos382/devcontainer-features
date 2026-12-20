#!/usr/bin/env bash
# Negative test: a second run with the same mirror.
#
# The second run exits with status 0, changes nothing, and prints only that there is nothing to change,
# without a warning, because the requested mirror is in effect. Covers names_url in
# src/apt-mirror/install.sh.
#
# The duplicate test cannot cover this: it has no values to pick for the two free-form options, so both
# of its runs would leave them empty.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stdout_file="$(mktemp)"
stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stdout_file}" "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/second_run_same_mirror \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# The first run. Its failure fails the case, and its messages stay in the log.
docker exec -e MIRROR='http://ftp.jp.debian.org/debian' "${container}" sh /mnt/f/install.sh
sources() {
  docker exec "${container}" sh -c 'cat /etc/apt/sources.list.d/*.sources'
}
before="$(sources)"

status=0
docker exec -e MIRROR='http://ftp.jp.debian.org/debian' "${container}" sh /mnt/f/install.sh >"${stdout_file}" 2>"${stderr_file}" || status=$?
cat "${stdout_file}"
cat "${stderr_file}" >&2

[ "${status}" -eq 0 ] || fail "expected exit status 0, got ${status}."
[ ! -s "${stderr_file}" ] || fail 'the second run printed to stderr.'
grep -qF 'apt-mirror: nothing to change in apt sources.' "${stdout_file}" ||
  fail 'the second run did not report that there was nothing to change.'
grep -qF 'URIs: http://ftp.jp.debian.org/debian/' <<<"${before}" ||
  fail 'the first run did not set the mirror.'
[ "$(sources)" = "${before}" ] || fail 'the apt sources were changed.'
