#!/usr/bin/env bash
# Negative test: a version without a signature, because it does not exist or is older than 0.155.0.
#
# install.sh exits with status 1, names the URL and the version, and does not install codex. Covers
# the download of the signature in src/codex/install.sh. The package itself is served, as for a
# release that is not signed.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# Assigned first, so that `set -e` stops the test when `docker info` fails.
host_arch="$(docker info --format '{{.Architecture}}')"
[ -n "${host_arch}" ] || fail 'docker info reported no architecture.'
case "${host_arch}" in
  x86_64 | aarch64) target="${host_arch}-unknown-linux-musl" ;;
  *)
    echo "Not run: Codex supports only x86_64 and aarch64 hosts, not ${host_arch}." >&2
    exit 77
    ;;
esac

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/missing_signature \
  -v "${PWD}/src/codex:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# install.sh hardcodes its endpoints, so the case runs a copy of the Feature with the URLs pointed at
# a local directory. Nothing else in the script is changed unless the case says so.
docker exec -i "${container}" sh -eu <<'EOS'
mkdir -p /tmp/srv
cp -R /mnt/f /tmp/f
sed -e "s#^RELEASES_URL=.*#RELEASES_URL='file:///tmp/srv'#" \
  -e "s#^COSIGN_RELEASES_URL=.*#COSIGN_RELEASES_URL='file:///tmp/srv/cosign'#" \
  /mnt/f/install.sh > /tmp/f/install.sh
[ "$(grep -c "_URL='file:///tmp/srv" /tmp/f/install.sh)" -eq 2 ]
EOS

# $1 is expanded by the shell in the container.
# shellcheck disable=SC2016
docker exec "${container}" sh -euc 'mkdir -p "$(dirname "$1")" && touch "$1"' sh \
  "/tmp/srv/download/rust-v0.154.0/codex-package-${target}.tar.gz"

status=0
docker exec -e _REMOTE_USER=root -e VERSION=0.154.0 "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "codex: failed to download the signature from file:///tmp/srv/download/rust-v0.154.0/codex-package-${target}.tar.gz.sigstore" "${stderr_file}" ||
  fail 'the message about the signature is missing.'
grep -qF "codex: if that was a 404, version '0.154.0' does not exist, or predates 0.155.0 and is unsigned; this Feature requires a signed package." "${stderr_file}" ||
  fail 'the hint about the version is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
