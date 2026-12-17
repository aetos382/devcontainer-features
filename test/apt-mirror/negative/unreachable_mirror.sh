#!/usr/bin/env bash
# Negative test: a mirror whose host does not resolve.
#
# install.sh rewrites the apt sources, finds with apt-get update that the mirror does not work, and
# exits with status 1. Covers the check after the rewriting in src/apt-mirror/install.sh, and its
# APT::Update::Error-Mode=any in particular: without it, apt-get update reports the failed fetch as a
# warning, and install.sh would succeed. The rewritten sources are not restored, because the failure
# ends the image build.
#
# The image is Debian, whose sources name the default host on every architecture. Ubuntu for arm64
# uses ports.ubuntu.com, which install.sh does not rewrite.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=apt-mirror/unreachable_mirror \
  -v "${PWD}/src/apt-mirror:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

status=0
docker exec -e MIRROR='http://nonexistent.invalid/debian' "${container}" sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "apt-mirror: apt-get update failed after rewriting apt sources (mirror='http://nonexistent.invalid/debian', security_mirror='')." "${stderr_file}" ||
  fail 'the message about apt-get update is missing.'
