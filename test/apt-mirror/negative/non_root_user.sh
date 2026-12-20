#!/usr/bin/env bash
# Negative test: install.sh run by an account other than root.
#
# install.sh exits with status 1 and leaves the apt sources untouched. Covers the root check in
# src/apt-mirror/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/non_root_user \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" mcr.microsoft.com/devcontainers/base:3-ubuntu26.04@sha256:91eff046d5c12318fc98e59258982b87ba896c467427ed8b5dab5a02107a5db7 sleep infinity)"

sources() {
  docker exec "${container}" sh -c 'cat /etc/apt/sources.list.d/*.sources'
}
before="$(sources)"

status=0
docker exec --user 1000 -e MIRROR='http://jp.archive.ubuntu.com/ubuntu' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'apt-mirror: install.sh must be run as root.' "${stderr_file}" ||
  fail 'the message about root is missing.'
[ "$(sources)" = "${before}" ] || fail 'the apt sources were changed.'
