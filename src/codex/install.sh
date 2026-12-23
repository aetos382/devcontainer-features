#!/bin/sh
set -eu

FEATURE_ID='codex'
INSTALL_DIR='/usr/local/lib/codex'
LINK_PATH='/usr/local/bin/codex'
MOUNT_POINT='/var/lib/codex'
SHARE_DIR="/usr/local/share/${FEATURE_ID}"

RELEASES_URL='https://github.com/openai/codex/releases'

# The release workflow of openai/codex signs without a key of its own: Sigstore issues a certificate
# that names the workflow and the tag it ran on. Requiring this identity is what makes the
# verification meaningful, since anyone can obtain a Sigstore signature under their own identity.
SIGNER_WORKFLOW='https://github.com/openai/codex/.github/workflows/rust-release.yml'
SIGNER_ISSUER='https://token.actions.githubusercontent.com'

# cosign checks that signature. It is used during the installation only and does not stay in the
# image. Its digests are pinned here, so that trust in it does not depend on the download. Renovate
# updates both lines (see renovate.json); by hand, take the digests from the release's asset list.
COSIGN_RELEASES_URL='https://github.com/sigstore/cosign/releases/download'
COSIGN_BINARIES='
51c91de4d1a42872db0067b48518175e8cb08f6c1d53c21bdc8cb1c552f53afe  v3.1.7/cosign-linux-amd64
c84ae4e7cf6e53144927a255cc74f160d737d916332d2e78eec681ec33b90977  v3.1.7/cosign-linux-arm64
'

# Option values reach install.sh as uppercased environment variables.
VERSION="${VERSION:-latest}"
PERSISTENCE="${PERSISTENCE:-true}"

# The failure paths of this script cannot be covered by the scenarios, because the harness treats a
# failed build as a failed test. The negative tests in test/codex/negative/ cover the ones whose
# comment names a test.

# The CLI does not enforce the boolean type, so a value such as "True" would otherwise be taken as
# false, and the Feature user would lose their login on every rebuild without a word. Covered by
# invalid_persistence.sh.
case "${PERSISTENCE}" in
  true | false) ;;
  *)
    echo "${FEATURE_ID}: invalid persistence '${PERSISTENCE}'; expected true or false." >&2
    exit 1
    ;;
esac

# The format is checked further down, once 'latest' is resolved, with grep, which judges each line on
# its own: a value with a newline would pass on its first line. Covered by version_with_newline.sh.
case "${VERSION}" in
  *[!0-9A-Za-z.-]*)
    echo "${FEATURE_ID}: invalid version '${VERSION}'; expected latest or a version such as 0.180.0." >&2
    exit 1
    ;;
esac

# Covered by non_root_user.sh.
if [ "$(id -u)" -ne 0 ]; then
  echo "${FEATURE_ID}: install.sh must be run as root." >&2
  exit 1
fi

# Covered by no_remote_user.sh.
if [ -z "${_REMOTE_USER:-}" ]; then
  echo "${FEATURE_ID}: _REMOTE_USER is not set; install.sh must be run by the devcontainer CLI." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# The Linux builds are statically linked against musl, so one build per architecture runs on any
# libc. Covered by unsupported_architecture.sh.
case "$(uname -m)" in
  x86_64 | amd64)
    TARGET='x86_64-unknown-linux-musl'
    COSIGN_ASSET='cosign-linux-amd64'
    ;;
  aarch64 | arm64)
    TARGET='aarch64-unknown-linux-musl'
    COSIGN_ASSET='cosign-linux-arm64'
    ;;
  *)
    echo "${FEATURE_ID}: unsupported architecture '$(uname -m)'; Codex is published for x86_64 and aarch64 only." >&2
    exit 1
    ;;
esac

MISSING_PACKAGES=''
add_missing_package() {
  # $1: command to probe, $2: package(s) providing it
  if ! command -v "$1" >/dev/null 2>&1; then
    MISSING_PACKAGES="${MISSING_PACKAGES} $2"
  fi
}

add_missing_package 'curl' 'curl ca-certificates'
add_missing_package 'tar' 'tar'
add_missing_package 'gzip' 'gzip'
add_missing_package 'sha256sum' 'coreutils'

# An image can ship curl while ca-certificates was skipped by --no-install-recommends; HTTPS then
# fails with a certificate error that reads like a missing release.
if command -v 'curl' >/dev/null 2>&1 && [ ! -e '/etc/ssl/certs/ca-certificates.crt' ]; then
  MISSING_PACKAGES="${MISSING_PACKAGES} ca-certificates"
fi

if [ -n "${MISSING_PACKAGES}" ]; then
  # Covered by no_apt_get.sh.
  if ! command -v 'apt-get' >/dev/null 2>&1; then
    echo "${FEATURE_ID}: a dependency has to be installed, but apt-get is not available. Use a Debian- or Ubuntu-based image." >&2
    exit 1
  fi
  apt-get update -y
  # Intentionally unquoted: MISSING_PACKAGES is a space-separated package list.
  # shellcheck disable=SC2086
  DEBIAN_FRONTEND='noninteractive' apt-get install -y --no-install-recommends ${MISSING_PACKAGES}
  rm -rf '/var/lib/apt/lists/'*
fi

if [ "${VERSION}" = 'latest' ]; then
  # The redirect of the release page rather than the GitHub API, whose rate limit for anonymous
  # requests is easily used up on shared runners. Covered by unresolvable_latest.sh.
  if ! LATEST_URL="$(curl -fsSLI --retry 3 -o /dev/null -w '%{url_effective}' "${RELEASES_URL}/latest")"; then
    echo "${FEATURE_ID}: could not resolve the latest release from ${RELEASES_URL}/latest (see curl's message above)." >&2
    echo "${FEATURE_ID}: setting the 'version' option to an exact version skips this lookup." >&2
    exit 1
  fi
  # Covered by unexpected_latest.sh.
  case "${LATEST_URL}" in
    */releases/tag/rust-v*) VERSION="${LATEST_URL##*/rust-v}" ;;
    *)
      echo "${FEATURE_ID}: ${RELEASES_URL}/latest leads to '${LATEST_URL}', which is not a release of the Codex CLI." >&2
      echo "${FEATURE_ID}: setting the 'version' option to an exact version skips this lookup." >&2
      exit 1
      ;;
  esac
fi
VERSION="${VERSION#v}"

# Covered by invalid_version.sh.
if ! printf '%s\n' "${VERSION}" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$'; then
  echo "${FEATURE_ID}: '${VERSION}' does not look like a Codex version; expected latest or a version such as 0.180.0." >&2
  exit 1
fi

ARCHIVE="codex-package-${TARGET}.tar.gz"
ARCHIVE_URL="${RELEASES_URL}/download/rust-v${VERSION}/${ARCHIVE}"

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "${TMP_DIR}"
}
# The signal traps exit rather than clean up directly: exiting runs the EXIT trap, so cleanup
# happens exactly once, and the script does not continue with its temp directory gone.
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# The signature comes first: it is small, and it tells a version that cannot be installed before
# hundreds of megabytes are downloaded. Covered by missing_signature.sh.
if ! curl -fsSL --retry 3 -o "${TMP_DIR}/${ARCHIVE}.sigstore" "${ARCHIVE_URL}.sigstore"; then
  echo "${FEATURE_ID}: failed to download the signature from ${ARCHIVE_URL}.sigstore (see curl's message above)." >&2
  echo "${FEATURE_ID}: if that was a 404, version '${VERSION}' does not exist, or predates 0.155.0 and is unsigned; this Feature requires a signed package." >&2
  exit 1
fi

COSIGN_ENTRY="$(printf '%s' "${COSIGN_BINARIES}" | grep "/${COSIGN_ASSET}\$")"
COSIGN_DIGEST="${COSIGN_ENTRY%% *}"
COSIGN_URL="${COSIGN_RELEASES_URL}/${COSIGN_ENTRY##* }"
# Covered by failed_cosign_download.sh.
if ! curl -fsSL --retry 3 -o "${TMP_DIR}/cosign" "${COSIGN_URL}"; then
  echo "${FEATURE_ID}: failed to download cosign, which verifies the signature, from ${COSIGN_URL} (see curl's message above)." >&2
  exit 1
fi
# Covered by tampered_cosign.sh.
if ! printf '%s  %s\n' "${COSIGN_DIGEST}" "${TMP_DIR}/cosign" | sha256sum -c --status; then
  echo "${FEATURE_ID}: checksum mismatch for ${COSIGN_URL}; expected ${COSIGN_DIGEST}." >&2
  exit 1
fi
chmod 755 "${TMP_DIR}/cosign"

# Covered by failed_archive_download.sh.
if ! curl -fsSL --retry 3 -o "${TMP_DIR}/${ARCHIVE}" "${ARCHIVE_URL}"; then
  echo "${FEATURE_ID}: failed to download the package from ${ARCHIVE_URL} (see curl's message above)." >&2
  exit 1
fi

# The identity ends with the tag, so a package of another release, however well signed, does not pass
# either. HOME is redirected because cosign caches Sigstore's trust root there. A modified package is
# covered by tampered_archive.sh, one of another release by signed_for_another_version.sh.
mkdir "${TMP_DIR}/home"
if ! HOME="${TMP_DIR}/home" "${TMP_DIR}/cosign" verify-blob \
  --bundle "${TMP_DIR}/${ARCHIVE}.sigstore" \
  --certificate-identity "${SIGNER_WORKFLOW}@refs/tags/rust-v${VERSION}" \
  --certificate-oidc-issuer "${SIGNER_ISSUER}" \
  "${TMP_DIR}/${ARCHIVE}"; then
  echo "${FEATURE_ID}: signature verification failed for ${ARCHIVE} ${VERSION} (see cosign's message above)." >&2
  echo "${FEATURE_ID}: cosign also needs to reach Sigstore's trust root at tuf-repo-cdn.sigstore.dev." >&2
  exit 1
fi

# --no-same-owner: as root, tar would otherwise give the files to the UID of the build machine's
# account, which may belong to a user of this image.
mkdir -m 755 "${TMP_DIR}/package"
tar -xzf "${TMP_DIR}/${ARCHIVE}" -C "${TMP_DIR}/package" --no-same-owner

# Run it before installing, so that a package that does not work on this image never replaces one
# that does. CODEX_HOME is redirected so that the run leaves nothing in root's home. Codex warns that
# this directory is a temporary one, so its stderr is shown only when it fails. Covered by
# binary_does_not_run.sh.
mkdir "${TMP_DIR}/codex-home"
if ! REPORTED_VERSION="$(CODEX_HOME="${TMP_DIR}/codex-home" "${TMP_DIR}/package/bin/codex" --version 2>"${TMP_DIR}/codex-stderr")"; then
  cat "${TMP_DIR}/codex-stderr" >&2
  echo "${FEATURE_ID}: the verified ${TARGET} build of Codex ${VERSION} failed to run on this image (see the error above)." >&2
  exit 1
fi
# 'codex --version' prints 'codex-cli 0.180.0'. Covered by another_version_reported.sh.
if [ "${REPORTED_VERSION##* }" != "${VERSION}" ]; then
  echo "${FEATURE_ID}: the package at ${ARCHIVE_URL} reports '${REPORTED_VERSION}', not the expected ${VERSION}." >&2
  exit 1
fi

# The whole package is kept together, because codex looks for its helpers (bwrap, rg) relative to its
# real path. The directory is replaced rather than written over, so that no file of an earlier
# version stays behind. Covered by second_run_without_persistence.sh.
rm -rf "${INSTALL_DIR}"
mkdir -p "$(dirname "${INSTALL_DIR}")"
mv "${TMP_DIR}/package" "${INSTALL_DIR}"
ln -sfn "${INSTALL_DIR}/bin/codex" "${LINK_PATH}"

mkdir -p "${SHARE_DIR}"
install -m 755 "${SCRIPT_DIR}/post-create.sh" "${SCRIPT_DIR}/entrypoint.sh" "${SHARE_DIR}/"
printf '%s\n' "${_REMOTE_USER}" > "${SHARE_DIR}/remote-user"

if [ "${PERSISTENCE}" = 'true' ]; then
  mkdir -p "${MOUNT_POINT}"

  # Docker initializes an empty named volume with the ownership of the image-side directory.
  if id -u "${_REMOTE_USER}" >/dev/null 2>&1; then
    chown "${_REMOTE_USER}:$(id -gn "${_REMOTE_USER}")" "${MOUNT_POINT}"
    chmod 700 "${MOUNT_POINT}"
  else
    echo "${FEATURE_ID}: warning: user '${_REMOTE_USER}' does not exist at build time; ${MOUNT_POINT} is left owned by root." >&2
  fi

  # The guard must live inside the snippet so that values from containerEnv, applied after the build,
  # win. The heredoc is quoted to keep $CODEX_HOME unexpanded, so the path is spelled out.
  cat > "/etc/profile.d/${FEATURE_ID}.sh" <<'EOS'
if [ -z "${CODEX_HOME:-}" ]; then
  export CODEX_HOME='/var/lib/codex'
fi
EOS
  chmod 644 "/etc/profile.d/${FEATURE_ID}.sh"

  # devcontainer-feature.json wires up entrypoint.sh and postCreateCommand unconditionally, because
  # neither can be made conditional on an option. This marker is what tells them persistence is on.
  : > "${SHARE_DIR}/persistence-enabled"
else
  # An earlier run on this image, such as one in a prebuilt base image, may have turned persistence
  # on. The later run wins, so undo what that run created. The mount point goes only when it is
  # empty: anything inside it is not this script's to delete. Covered by
  # second_run_without_persistence.sh.
  rm -f "${SHARE_DIR}/persistence-enabled" "/etc/profile.d/${FEATURE_ID}.sh"
  if [ -d "${MOUNT_POINT}" ] && [ -z "$(ls -A "${MOUNT_POINT}")" ]; then
    rmdir "${MOUNT_POINT}"
  fi
fi

echo "${FEATURE_ID}: installed Codex ${VERSION} (${TARGET}) at ${INSTALL_DIR}, linked from ${LINK_PATH}"
