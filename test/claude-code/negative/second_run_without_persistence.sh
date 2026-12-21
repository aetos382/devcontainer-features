#!/usr/bin/env bash
# Second run: persistence turned on by the first run and off by the second.
#
# The second run of install.sh exits with status 0 and leaves persistence off: no marker, no
# profile.d snippet, and no mount point. This happens when a base image was prebuilt with the
# default options and the Feature user sets persistence to false. Covers the branch of
# src/claude-code/install.sh that undoes an earlier run. The duplicate test cannot express it,
# because its last run always uses the defaults, which turn persistence on. The binary is a script
# that prints the version, released and signed as in another_release_at_the_url.sh, so that the
# case downloads nothing.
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
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/second_run_without_persistence \
  -v "${PWD}/src/claude-code:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive \
  apt-get install -y -qq --no-install-recommends curl gnupg ca-certificates' >/dev/null
# install.sh hardcodes its endpoints, so the case runs a copy with the URLs pointed at a local
# directory. Nothing else in the script is changed unless the case says so. The copy sits in a copy
# of the Feature's directory, because install.sh installs the files next to it.
docker exec -i "${container}" sh -eu <<'EOS'
mkdir -p /tmp/srv/9.9.9
cp -R /mnt/f /tmp/f
sed -e 's#https://downloads.claude.ai/claude-code-releases#file:///tmp/srv#' \
  -e 's#https://downloads.claude.ai/keys/claude-code.asc#file:///tmp/srv/claude-code.asc#' \
  /mnt/f/install.sh > /tmp/f/install.sh
grep -qF "'file:///tmp/srv'" /tmp/f/install.sh
grep -qF "'file:///tmp/srv/claude-code.asc'" /tmp/f/install.sh
EOS
docker exec -i "${container}" sh -eu -s "${platform}" <<'EOS'
mkdir -m 700 /tmp/signer
export GNUPGHOME=/tmp/signer
cd /tmp/srv/9.9.9
gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
  --quick-generate-key 'Release signing <signing@example.com>' default default never
fingerprint="$(gpg --batch --with-colons --fingerprint 'signing@example.com' | awk -F: '/^fpr:/ { print $10; exit }')"
sed -i "s/^SIGNING_KEY_FINGERPRINT=.*/SIGNING_KEY_FINGERPRINT='${fingerprint}'/" /tmp/f/install.sh
grep -qF "${fingerprint}" /tmp/f/install.sh
mkdir "$1"
cat > "$1/claude" <<'EOB'
#!/bin/sh
echo '9.9.9 (Claude Code)'
EOB
checksum="$(sha256sum "$1/claude" | cut -d ' ' -f 1)"
printf '{"platforms": {"%s": {"checksum": "%s"}}}\n' "$1" "${checksum}" > manifest.json
gpg --batch --detach-sign --output manifest.json.sig manifest.json
gpg --batch --armor --export > /tmp/srv/claude-code.asc
EOS

# The first run is not allowed to fail, and its messages stay in the log.
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 -e PERSISTENCE=true "${container}" sh /tmp/f/install.sh
docker exec "${container}" test -e /usr/local/share/claude-code/persistence-enabled ||
  fail 'the first run did not turn persistence on.'

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 -e PERSISTENCE=false "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 0 ] || fail "expected exit status 0, got ${status}."
docker exec "${container}" test -x /usr/local/bin/claude ||
  fail '/usr/local/bin/claude is missing.'
docker exec "${container}" test ! -e /usr/local/share/claude-code/persistence-enabled ||
  fail 'the persistence marker is still there.'
docker exec "${container}" test ! -e /etc/profile.d/claude-code.sh ||
  fail '/etc/profile.d/claude-code.sh is still there.'
docker exec "${container}" test ! -e /var/lib/claude-code ||
  fail '/var/lib/claude-code is still there.'
