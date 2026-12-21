#!/usr/bin/env bash
# Negative test: an unsupported architecture.
#
# install.sh exits with status 1 and names the architecture, before any package is installed or
# anything is downloaded. Covers the architecture check in src/claude-code/install.sh.
#
# `linux32` (from util-linux) makes `uname -m` report `i686` on an x86_64 host, which exercises the
# check without emulating another CPU. The test does not apply to other hosts.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# Assigned first, so that `set -e` stops the test when `docker info` fails.
host_arch="$(docker info --format '{{.Architecture}}')"
[ -n "${host_arch}" ] || fail 'docker info reported no architecture.'
if [ "${host_arch}" != x86_64 ]; then
  echo "Not run: linux32 reports i686 only on an x86_64 host, not ${host_arch}." >&2
  exit 77
fi

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/unsupported_architecture \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# The check of curl at the end needs an image without curl.
docker exec "${container}" sh -c '! command -v curl' >/dev/null ||
  fail 'the image already has curl, so the check of curl at the end cannot tell anything.'

status=0
docker exec -e _REMOTE_USER=root "${container}" linux32 sh /mnt/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "claude-code: unsupported architecture 'i686'; Claude Code is published for x86_64 and aarch64 only." "${stderr_file}" ||
  fail 'the message about the architecture is missing.'
docker exec "${container}" sh -c '! command -v curl' >/dev/null ||
  fail 'curl was installed before the architecture check.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
