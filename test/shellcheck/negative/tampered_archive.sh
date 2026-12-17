#!/usr/bin/env bash
# Negative test: an archive that does not match the pinned digest.
#
# install.sh exits with status 1, prints both digests, and does not install shellcheck. Covers the
# digest check in src/shellcheck/install.sh. The name of the archive depends on the architecture, so
# the test works it out from the Docker host.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# Assigned first, so that `set -e` stops the test when `docker info` fails.
host_arch="$(docker info --format '{{.Architecture}}')"
[ -n "${host_arch}" ] || fail 'docker info reported no architecture.'

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=shellcheck/tampered_archive \
  -v "${PWD}/src/shellcheck:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

# install.sh hardcodes its download URL, so the case runs a copy with the URL pointed at a local
# directory. Nothing else in the script is changed.
docker exec "${container}" sh -c 'mkdir -p /tmp/srv
  sed "s#https://github.com/koalaman/shellcheck/releases/download#file:///tmp/srv#" \
    /mnt/f/install.sh > /tmp/patched.sh
  grep -qF "file:///tmp/srv" /tmp/patched.sh' ||
  fail 'the download URL in install.sh was not found.'
docker exec -i "${container}" sh -eu -s "${host_arch}" <<'EOS'
archive="$(sed -n "s/^[a-f0-9]\{64\}  \(shellcheck-v[0-9.]*\.linux\.$1\.tar\.gz\)$/\1/p" /mnt/f/install.sh)"
[ -n "${archive}" ] || { echo "no pinned archive for $1" >&2; exit 1; }
version="${archive#shellcheck-}"
version="${version%%.linux.*}"
mkdir -p "/tmp/srv/${version}"
printf 'tampered' > "/tmp/srv/${version}/${archive}"
EOS

status=0
docker exec "${container}" sh /tmp/patched.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'shellcheck: sha256 mismatch for shellcheck-v' "${stderr_file}" ||
  fail 'the message about the digest is missing.'
grep -qF 'shellcheck: expected ' "${stderr_file}" ||
  fail 'the expected digest is missing.'
grep -qF "shellcheck: got      $(printf 'tampered' | docker exec -i "${container}" sha256sum | cut -d ' ' -f 1)." "${stderr_file}" ||
  fail 'the digest of the download is missing.'
docker exec "${container}" test ! -e /usr/local/bin/shellcheck ||
  fail '/usr/local/bin/shellcheck exists.'
