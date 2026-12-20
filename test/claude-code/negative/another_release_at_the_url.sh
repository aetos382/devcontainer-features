#!/usr/bin/env bash
# Negative test: another release, correctly signed, served at the URL of the requested version.
#
# The signature and the checksum verify, and install.sh exits with status 1 because the binary reports
# another version, and does not install claude. Covers the check of the version that the downloaded
# binary reports in src/claude-code/install.sh: the version appears only in the URL, so nothing else
# notices this. The binary is a script that prints a version. A throwaway key stands in for the
# signing key, so its fingerprint replaces the pinned one in the copy of install.sh that the case runs.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# Assigned first, so that `set -e` stops the test when `docker info` fails.
host_arch="$(docker info --format '{{.Architecture}}')"
[ -n "${host_arch}" ] || fail 'docker info reported no architecture.'
case "${host_arch}" in
  x86_64) platform='linux-x64' ;;
  aarch64) platform='linux-arm64' ;;
  *)
    echo "Not run: Claude Code supports only x86_64 and aarch64 hosts, not ${host_arch}." >&2
    exit 77
    ;;
esac

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/another_release_at_the_url \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive \
  apt-get install -y -qq --no-install-recommends curl gnupg ca-certificates' >/dev/null
# install.sh hardcodes its endpoints, so the case runs a copy with the URLs pointed at a local
# directory. Nothing else in the script is changed unless the case says so.
docker exec -i "${container}" sh -eu <<'EOS'
mkdir -p /tmp/srv/9.9.9
sed -e 's#https://downloads.claude.ai/claude-code-releases#file:///tmp/srv#' \
  -e 's#https://downloads.claude.ai/keys/claude-code.asc#file:///tmp/srv/claude-code.asc#' \
  /mnt/f/install.sh > /tmp/patched.sh
grep -qF "'file:///tmp/srv'" /tmp/patched.sh
grep -qF "'file:///tmp/srv/claude-code.asc'" /tmp/patched.sh
EOS
docker exec -i "${container}" sh -eu -s "${platform}" <<'EOS'
mkdir -m 700 /tmp/signer
export GNUPGHOME=/tmp/signer
cd /tmp/srv/9.9.9
gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
  --quick-generate-key 'Release signing <signing@example.com>' default default never
fingerprint="$(gpg --batch --with-colons --fingerprint 'signing@example.com' | awk -F: '/^fpr:/ { print $10; exit }')"
sed -i "s/^SIGNING_KEY_FINGERPRINT=.*/SIGNING_KEY_FINGERPRINT='${fingerprint}'/" /tmp/patched.sh
grep -qF "${fingerprint}" /tmp/patched.sh
mkdir "$1"
cat > "$1/claude" <<'EOB'
#!/bin/sh
echo '8.8.8 (Claude Code)'
EOB
checksum="$(sha256sum "$1/claude" | cut -d ' ' -f 1)"
printf '{"platforms": {"%s": {"checksum": "%s"}}}\n' "$1" "${checksum}" > manifest.json
gpg --batch --detach-sign --output manifest.json.sig manifest.json
gpg --batch --armor --export > /tmp/srv/claude-code.asc
EOS

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 "${container}" sh /tmp/patched.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF "claude-code: the binary at file:///tmp/srv/9.9.9/${platform}/claude reports '8.8.8 (Claude Code)', not the expected 9.9.9." "${stderr_file}" ||
  fail 'the message about the version is missing.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
