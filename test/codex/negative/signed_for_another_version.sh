#!/usr/bin/env bash
# Negative test: an unmodified package with a genuine signature, but of another release.
#
# install.sh exits with status 1 because the signer's identity names the tag of the other release,
# and does not install codex. Covers the certificate identity that src/codex/install.sh passes to
# cosign, which is also what refuses a package signed by anyone but the release workflow.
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
container="$(docker run -d --label dev-container-feature-development.negative-test=codex/signed_for_another_version \
  -v "${PWD}/src/codex:/mnt/f:ro" debian:13@sha256:913f6706df59a68922d1dd08f78c2476560a8d367897200a6005b00e5f67c2d5 sleep infinity)"

docker exec "${container}" sh -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive \
  apt-get install -y -qq --no-install-recommends curl ca-certificates' >/dev/null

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

# The genuine cosign, from its genuine URL, does the verification.
docker exec "${container}" sed -i \
  "s#^COSIGN_RELEASES_URL=.*#COSIGN_RELEASES_URL='https://github.com/sigstore/cosign/releases/download'#" /tmp/f/install.sh

# The release also signs its bwrap binary, which is far smaller than the package. It is served here
# as the package, with its genuine signature.
docker exec -i "${container}" sh -eu -s "${target}" <<'EOS'
release=/tmp/srv/download/rust-v0.179.0
mkdir -p "${release}"
cd "${release}"
url=https://github.com/openai/codex/releases/download/rust-v0.180.0
curl -fsSL --retry 3 "${url}/bwrap-$1.tar.gz" | tar -xz
mv "bwrap-$1" "codex-package-$1.tar.gz"
curl -fsSL --retry 3 -o "codex-package-$1.tar.gz.sigstore" "${url}/bwrap-$1.sigstore"
EOS

status=0
docker exec -e _REMOTE_USER=root -e VERSION=0.179.0 "${container}" sh /tmp/f/install.sh 2>"${stderr_file}" || status=$?
cat "${stderr_file}" >&2

[ "${status}" -eq 1 ] || fail "expected exit status 1, got ${status}."
# cosign fails without network access too, so its reason is checked as well.
grep -qF 'none of the expected identities matched what was in the certificate' "${stderr_file}" ||
  fail 'cosign did not fail because of the identity.'
grep -qF "codex: signature verification failed for codex-package-${target}.tar.gz 0.179.0" "${stderr_file}" ||
  fail 'the message about the signature is missing.'
docker exec "${container}" sh -c '[ ! -e /usr/local/bin/codex ] && [ ! -e /usr/local/lib/codex ]' ||
  fail 'codex was installed.'
