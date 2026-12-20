#!/usr/bin/env bash
# Negative test: a distribution other than Ubuntu and Debian.
#
# install.sh exits with status 1, names the distributions it supports, and leaves the apt sources
# untouched. Covers the distribution check in src/apt-mirror/install.sh. The distribution is faked by
# editing /etc/os-release, so that the case needs no image outside base-images of ci.yml.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/unsupported_distribution \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" mcr.microsoft.com/devcontainers/base:3-ubuntu26.04@sha256:91eff046d5c12318fc98e59258982b87ba896c467427ed8b5dab5a02107a5db7 sleep infinity)"

docker exec "${container}" sed -i 's/^ID=.*/ID=fedora/' /etc/os-release
sources() {
  docker exec "${container}" sh -c 'cat /etc/apt/sources.list.d/*.sources'
}
before="$(sources)"

status=0
docker exec -e MIRROR='http://example.com/fedora' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "apt-mirror: this feature only supports Ubuntu and Debian images (ID in /etc/os-release is 'fedora')." "${stderr_file}" ||
  fail 'the message about the distribution is missing.'
[ "$(sources)" = "${before}" ] || fail 'the apt sources were changed.'
