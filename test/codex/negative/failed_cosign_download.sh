#!/usr/bin/env bash
# Negative test: cosign cannot be downloaded.
#
# install.sh exits with status 1, names the URL, and does not install codex. Covers the download of
# cosign in src/codex/install.sh.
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
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/failed_cosign_download \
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

# The package holds nothing but a script in place of codex.
docker exec -i "${container}" sh -eu -s "${target}" <<'EOS'
release=/tmp/srv/download/rust-v9.9.9
mkdir -p "${release}" /tmp/package/bin
cat > /tmp/package/bin/codex <<'EOB'
#!/bin/sh
echo 'codex-cli 9.9.9'
EOB
chmod 755 /tmp/package/bin/codex
tar -czf "${release}/codex-package-$1.tar.gz" -C /tmp/package .
echo '{}' > "${release}/codex-package-$1.tar.gz.sigstore"
EOS

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'codex: failed to download cosign, which verifies the signature, from file:///tmp/srv/cosign/v' "${stderr_file}" ||
  fail 'the message about cosign is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
