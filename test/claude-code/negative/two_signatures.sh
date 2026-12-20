#!/usr/bin/env bash
# Negative test: a signature from the pinned key, which has since expired, next to a valid one from
# another key.
#
# install.sh exits with status 1 and does not install claude. Covers the requirement of exactly one
# signature in src/claude-code/install.sh: the signature of the pinned key supplies a VALIDSIG with the
# pinned fingerprint, and the other one a GOODSIG, so the checks of those two lines accept the pair. A
# throwaway key stands in for the signing key, so its fingerprint replaces the pinned one in the copy
# of install.sh that the case runs.
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

stderr_file="$(mktemp)"
container=''
trap 'rm -f "${stderr_file}"; [ -z "${container}" ] || docker rm -f "${container}" >/dev/null' EXIT
container="$(docker run -d --label dev-container-feature-development.negative-test=claude-code/two_signatures \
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
docker exec -i "${container}" sh -eu <<'EOS'
mkdir -m 700 /tmp/signer
export GNUPGHOME=/tmp/signer
cd /tmp/srv/9.9.9
gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
  --quick-generate-key 'Pinned stand-in <pinned@example.com>' default default seconds=5
fingerprint="$(gpg --batch --with-colons --fingerprint 'pinned@example.com' | awk -F: '/^fpr:/ { print $10; exit }')"
sed -i "s/^SIGNING_KEY_FINGERPRINT=.*/SIGNING_KEY_FINGERPRINT='${fingerprint}'/" /tmp/patched.sh
grep -qF "${fingerprint}" /tmp/patched.sh
echo '{}' > manifest.json
gpg --batch --local-user "${fingerprint}" --detach-sign --output pinned.sig manifest.json
sleep 6
gpg --batch --quiet --pinentry-mode loopback --passphrase '' \
  --quick-generate-key 'Other <other@example.com>' default default never
other="$(gpg --batch --with-colons --fingerprint 'other@example.com' | awk -F: '/^fpr:/ { print $10; exit }')"
gpg --batch --local-user "${other}" --detach-sign --output other.sig manifest.json
cat pinned.sig other.sig > manifest.json.sig
gpg --batch --armor --export > /tmp/srv/claude-code.asc
EOS

status=0
docker exec -e _REMOTE_USER=root -e VERSION=9.9.9 "${container}" sh /tmp/patched.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
grep -qF 'claude-code: signature verification failed for the 9.9.9 release manifest.' "${stderr_file}" ||
  fail 'the message about the signature is missing.'
grep -qF 'claude-code:   gpg: Good signature from "Pinned stand-in <pinned@example.com>" [expired]' "${stderr_file}" ||
  fail 'gpg did not report the expired signature, so the case is not set up.'
grep -qF 'claude-code:   gpg: Good signature from "Other <other@example.com>"' "${stderr_file}" ||
  fail 'gpg did not report the other signature, so the case is not set up.'
docker exec "${container}" test ! -e /usr/local/bin/claude ||
  fail '/usr/local/bin/claude exists.'
