#!/usr/bin/env bash
# Second run: another version, and persistence turned on by the first run and off by the second.
#
# The second run of install.sh exits with status 0, replaces the installed version with its own, and
# leaves persistence off: no marker, no profile.d snippet, and no mount point. This happens when a
# base image was prebuilt with the default options and the Feature user sets a version and turns
# persistence off. Covers the replacement of the package and the branch that undoes an earlier run in
# src/codex/install.sh. The duplicate test cannot express either: both of its runs install the latest
# version, and the last one always uses the defaults, which turn persistence on.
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
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/second_run_without_persistence \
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

# The packages hold nothing but a script in place of codex. The one of the first version also has a
# file that the second lacks.
docker exec -i "${container}" sh -eu -s "${target}" <<'EOS'
mkdir -p /tmp/package/bin
touch /tmp/package/only-in-9.9.8
for version in 9.9.8 9.9.9; do
  release="/tmp/srv/download/rust-v${version}"
  mkdir -p "${release}"
  printf '#!/bin/sh\necho "codex-cli %s"\n' "${version}" > /tmp/package/bin/codex
  chmod 755 /tmp/package/bin/codex
  tar -czf "${release}/codex-package-$1.tar.gz" -C /tmp/package .
  echo '{}' > "${release}/codex-package-$1.tar.gz.sigstore"
  rm -f /tmp/package/only-in-9.9.8
done
EOS

# The first run is not allowed to fail, and its messages stay in the log.
docker exec -e _REMOTE_USER=root -e VERSION=9.9.8 -e PERSISTENCE=true "${container}" sh /tmp/f/install.sh
docker exec "${container}" test -e /usr/local/share/codex/persistence-enabled ||
  fail 'the first run did not turn persistence on.'
docker exec "${container}" test -e /usr/local/lib/codex/only-in-9.9.8 ||
  fail 'the first run did not install the package of 9.9.8.'

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 -e PERSISTENCE=false "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 0 ] || fail "expected exit status 0, got ${status}."
installed="$(docker exec "${container}" codex --version)"
[ "${installed}" = 'codex-cli 9.9.9' ] || fail "expected codex-cli 9.9.9, got '${installed}'."
docker exec "${container}" test ! -e /usr/local/lib/codex/only-in-9.9.8 ||
  fail 'a file of the earlier version is still there.'
docker exec "${container}" test ! -e /usr/local/share/codex/persistence-enabled ||
  fail 'the persistence marker is still there.'
docker exec "${container}" test ! -e /etc/profile.d/codex.sh ||
  fail '/etc/profile.d/codex.sh is still there.'
docker exec "${container}" test ! -e /var/lib/codex ||
  fail '/var/lib/codex is still there.'
