#!/usr/bin/env bash
# Negative test: the latest release cannot be looked up.
#
# install.sh exits with status 1, names the URL, and does not install codex. Covers the lookup of
# the latest release in src/codex/install.sh.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/unresolvable_latest \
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

status=0
docker exec -e _REMOTE_USER=root -e VERSION=latest "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'codex: could not resolve the latest release from file:///tmp/srv/latest' "${stderr_file}" ||
  fail 'the message about the lookup is missing.'
grep -qF "codex: setting the 'version' option to an exact version skips this lookup." "${stderr_file}" ||
  fail 'the hint about the version option is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
