#!/usr/bin/env bash
# Negative test: a second run with another mirror, and a security_mirror that the first run did not set.
#
# The second run exits with status 0. It cannot switch the archive from one mirror to another, so it
# warns and leaves the first mirror in place. The security archive still names its default, so it is
# rewritten. Covers the handling of each archive on its own in src/apt-mirror/install.sh.
#
# The duplicate test cannot cover this: it has no values to pick for the two free-form options, so both
# of its runs would leave them empty.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/second_run_another_mirror \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# The first run. Its failure fails the case, and its messages stay in the log.
docker exec -e MIRROR='http://ftp.jp.debian.org/debian' "${container}" sh /mnt/f/install.sh

status=0
docker exec -e MIRROR='http://ftp.us.debian.org/debian' \
  -e SECURITY_MIRROR='http://security.debian.org/debian-security' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 0 ] || fail "expected exit status 0, got ${status}."
grep -qF "apt-mirror: no apt source for deb.debian.org/debian found in /etc/apt/sources.list.d/*.sources; 'mirror' (http://ftp.us.debian.org/debian) is NOT in effect." "${stderr_file}" ||
  fail 'the warning about mirror is missing.'
uris="$(docker exec "${container}" grep -h '^URIs:' /etc/apt/sources.list.d/debian.sources)"
grep -qFx 'URIs: http://ftp.jp.debian.org/debian/' <<<"${uris}" ||
  fail 'the mirror of the first run is no longer in place.'
grep -qFx 'URIs: http://security.debian.org/debian-security/' <<<"${uris}" ||
  fail 'the security archive was not rewritten.'
