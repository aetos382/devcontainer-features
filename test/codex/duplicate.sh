#!/bin/bash
# Ensures that a second run follows its own options, as NOTES.md describes: persistence, off in the
# first run and on in the second, ends up on, and a single working codex is left.
#
# The CLI installs first with the values it picks (PERSISTENCE, false) and last with the defaults
# (PERSISTENCE__DEFAULT, true). The opposite order cannot happen here;
# test/codex/negative/second_run_without_persistence.sh covers it.
#
# The command strings passed to 'bash -c' are single-quoted so that '$' reaches the nested shell
# unexpanded, which is what SC2016 warns about.
# shellcheck disable=SC2016
set -e

# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

# Guards the premise of this test: with the same values twice, the CLI runs install.sh only once.
check 'the two installations used different persistence' bash -c '[ "${PERSISTENCE}" = "false" ] && [ "${PERSISTENCE__DEFAULT}" = "true" ]'
check 'codex runs after the second installation' bash -c 'set -o pipefail; HOME="$(mktemp -d)" codex --version | grep -qE "^codex-cli [0-9]+\.[0-9]+\.[0-9]+"'
check 'exactly one codex is on PATH' bash -c 'set -o pipefail; [ "$(type -ap codex | wc -l)" -eq 1 ]'
check 'the package was not nested into the earlier one' bash -c '[ -x /usr/local/lib/codex/bin/codex ] && [ ! -e /usr/local/lib/codex/package ]'
check 'the persistence marker is installed' bash -c '[ -e /usr/local/share/codex/persistence-enabled ]'
check 'the profile.d snippet is installed' bash -c '[ -e /etc/profile.d/codex.sh ]'
check 'CODEX_HOME points at the volume in a login shell' bash -c '[ "$(bash -lc "printenv CODEX_HOME")" = "/var/lib/codex" ]'

reportResults
