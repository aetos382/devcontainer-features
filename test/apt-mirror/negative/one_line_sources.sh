#!/usr/bin/env bash
# Negative test: default hosts named only in a one-line sources.list.
#
# install.sh rewrites only the deb822 *.sources files. It exits with status 0, warns that the option is
# not in effect, and leaves sources.list untouched. Covers the choice of files to rewrite in
# src/apt-mirror/install.sh. Releases older than the supported ones ship their sources this way.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/one_line_sources \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" mcr.microsoft.com/devcontainers/base:3-ubuntu26.04@sha256:91eff046d5c12318fc98e59258982b87ba896c467427ed8b5dab5a02107a5db7 sleep infinity)"

docker exec "${container}" sh -c 'rm -f /etc/apt/sources.list.d/*.sources
  echo "deb http://archive.ubuntu.com/ubuntu/ resolute main" > /etc/apt/sources.list'

status=0
docker exec -e MIRROR='http://jp.archive.ubuntu.com/ubuntu' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 0 ] || fail "expected exit status 0, got ${status}."
grep -qF "apt-mirror: no apt source for archive.ubuntu.com/ubuntu found in /etc/apt/sources.list.d/*.sources; 'mirror' (http://jp.archive.ubuntu.com/ubuntu) is NOT in effect." "${stderr_file}" ||
  fail 'the warning about mirror is missing.'
docker exec "${container}" grep -qFx 'deb http://archive.ubuntu.com/ubuntu/ resolute main' /etc/apt/sources.list ||
  fail 'sources.list was changed.'
