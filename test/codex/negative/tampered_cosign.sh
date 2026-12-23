#!/usr/bin/env bash
# Negative test: a cosign that does not match the pinned digest.
#
# install.sh exits with status 1 and does not install codex. Covers the checksum of cosign in
# src/codex/install.sh, without which a tampered cosign could accept any package. The cosign that is
# served would accept the package.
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
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/tampered_cosign \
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

# A script that accepts everything stands in for cosign, and its digest replaces the pinned ones, so
# that the case gets as far as it needs to without a package that openai/codex signed.
docker exec -i "${container}" sh -eu <<'EOS'
printf '#!/bin/sh\nexit 0\n' > /tmp/cosign
digest="$(sha256sum /tmp/cosign | cut -d ' ' -f 1)"
sed -i -E "s#^[a-f0-9]{64}  v#${digest}  v#" /tmp/f/install.sh
[ "$(grep -c "^${digest}  v" /tmp/f/install.sh)" -eq 2 ]
sed -n -E 's#^[a-f0-9]{64}  (v.*)#\1#p' /tmp/f/install.sh | while read -r path; do
  mkdir -p "/tmp/srv/cosign/${path%/*}"
  cp /tmp/cosign "/tmp/srv/cosign/${path}"
done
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

# ${f} is expanded by the shell in the container.
# shellcheck disable=SC2016
docker exec "${container}" sh -euc 'for f in /tmp/srv/cosign/*/*; do echo "# tampered" >> "${f}"; done'

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'codex: checksum mismatch for file:///tmp/srv/cosign/v' "${stderr_file}" ||
  fail 'the message about the checksum is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
