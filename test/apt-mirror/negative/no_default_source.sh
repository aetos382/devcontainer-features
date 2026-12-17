#!/usr/bin/env bash
# Negative test: apt sources that name neither the default hosts nor the requested mirror.
#
# This is what an image that already points at another mirror, or an Ubuntu image for arm64, looks like
# to install.sh. It exits with status 0, so that such an image does not break the build, warns once per
# option, and leaves the sources untouched. Covers warn_not_in_effect in src/apt-mirror/install.sh. The
# Ubuntu scenarios on arm64 check that the sources are left alone, but a scenario cannot see the
# warnings, which are part of the build output.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/no_default_source \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" mcr.microsoft.com/devcontainers/base:3-ubuntu26.04@sha256:91eff046d5c12318fc98e59258982b87ba896c467427ed8b5dab5a02107a5db7 sleep infinity)"

# On arm64, the sources name ports.ubuntu.com already, and this changes nothing.
docker exec "${container}" sed -i 's#//[a-z]*\.ubuntu\.com/ubuntu/#//ports.ubuntu.com/ubuntu-ports/#' \
  /etc/apt/sources.list.d/ubuntu.sources
sources() {
  docker exec "${container}" sh -c 'cat /etc/apt/sources.list.d/*.sources'
}
before="$(sources)"
grep -qF 'ports.ubuntu.com/ubuntu-ports' <<<"${before}" ||
  fail 'the sources do not name ports.ubuntu.com, so the case is not set up.'

status=0
docker exec -e MIRROR='http://jp.archive.ubuntu.com/ubuntu' \
  -e SECURITY_MIRROR='http://jp.archive.ubuntu.com/ubuntu' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 0 ] || fail "expected exit status 0, got ${status}."
grep -qF "apt-mirror: no apt source for archive.ubuntu.com/ubuntu found in /etc/apt/sources.list.d/*.sources; 'mirror' (http://jp.archive.ubuntu.com/ubuntu) is NOT in effect." "${stderr_file}" ||
  fail 'the warning about mirror is missing.'
grep -qF "apt-mirror: no apt source for security.ubuntu.com/ubuntu found in /etc/apt/sources.list.d/*.sources; 'security_mirror' (http://jp.archive.ubuntu.com/ubuntu) is NOT in effect." "${stderr_file}" ||
  fail 'the warning about security_mirror is missing.'
[ "$(sources)" = "${before}" ] || fail 'the apt sources were changed.'
