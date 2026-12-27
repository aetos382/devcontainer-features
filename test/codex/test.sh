#!/bin/bash
# Ensures that the CLI is installed system-wide and runnable, and that the volume is mounted,
# writable, selected as CODEX_HOME by default, and that the post-create
# script is installed and warns appropriately when CODEX_HOME is unset.
#
# A command string passed to 'bash -c' is single-quoted whenever it holds no value of this script's
# own, so that its '$' reaches that nested shell unexpanded; SC2016 flags exactly that and is not a
# finding here. The checks that do pass a value in use double quotes instead.
# shellcheck disable=SC2016
set -e

# dev-container-features-test-lib is provided by the devcontainer CLI inside the test container, so
# ShellCheck has nothing to follow here. Suppressed per call site rather than for the whole
# directory, to keep a mistyped path to a script that does live in the repository detectable.
# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

MOUNT_POINT='/var/lib/codex'

check 'codex resolves to the system-wide install' bash -c '[ "$(command -v codex)" = "/usr/local/bin/codex" ]'
check 'the package is root-owned and codex is executable' bash -c '[ "$(stat -L -c "%U %a" /usr/local/bin/codex)" = "root 755" ] && [ -z "$(find /usr/local/lib/codex ! -user root -print -quit)" ]'
check 'the helpers are installed with the CLI' bash -c '[ -x /usr/local/lib/codex/codex-path/rg ] && [ -x /usr/local/lib/codex/codex-resources/bwrap ]'
check 'cosign does not stay in the image' bash -c '! command -v cosign'

# HOME is redirected so that the run does not create ~/.codex in the test container.
check 'codex runs and reports a version' bash -c 'set -o pipefail; HOME="$(mktemp -d)" codex --version | grep -qE "^codex-cli [0-9]+\.[0-9]+\.[0-9]+"'

check 'mount point is a mount' grep -q " $MOUNT_POINT " '/proc/mounts'
check 'mount point is writable' test -w "$MOUNT_POINT"
check 'CODEX_HOME defaults to mount point' bash -c "[ \"\$(bash -lc 'printenv CODEX_HOME')\" = '$MOUNT_POINT' ]"
check 'post-create script is installed' test -x '/usr/local/share/codex/post-create.sh'

check 'post-create warns and exits 0 when CODEX_HOME is unset' bash -c '
  out=$(env -u CODEX_HOME /usr/local/share/codex/post-create.sh 2>&1)
  status=$?
  [ "$status" -eq 0 ] && echo "$out" | grep -q "CODEX_HOME is not set"
'

reportResults
