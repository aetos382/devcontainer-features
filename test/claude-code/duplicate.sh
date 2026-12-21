#!/bin/bash
# Ensures that a second run follows its own options, as NOTES.md describes: persistence, off in the
# first run and on in the second, ends up on, and a single working claude is left.
#
# The CLI installs first with the values it picks (VERSION, stable; PERSISTENCE, false) and last
# with the defaults (VERSION__DEFAULT, latest; PERSISTENCE__DEFAULT, true). Which version is left
# is not asserted: latest may resolve to the version stable did. The opposite order of persistence
# cannot happen here; test/claude-code/negative/second_run_without_persistence.sh covers it.
#
# The command strings passed to 'bash -c' are single-quoted so that '$' reaches the nested shell
# unexpanded, which is what SC2016 warns about.
# shellcheck disable=SC2016
set -e

# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

# Guards the premise of this test: with the same values twice, the CLI runs install.sh only once.
check 'the two installations used different persistence' bash -c '[ "${PERSISTENCE}" = "false" ] && [ "${PERSISTENCE__DEFAULT}" = "true" ]'
check 'claude runs after the second installation' bash -c 'set -o pipefail; HOME="$(mktemp -d)" claude --version | grep -qE "^[0-9]+\.[0-9]+\.[0-9]+"'
check 'exactly one claude is on PATH' bash -c 'set -o pipefail; [ "$(type -ap claude | wc -l)" -eq 1 ]'
check 'the persistence marker is installed' bash -c '[ -e /usr/local/share/claude-code/persistence-enabled ]'
check 'the profile.d snippet is installed' bash -c '[ -e /etc/profile.d/claude-code.sh ]'
check 'CLAUDE_CONFIG_DIR points at the volume in a login shell' bash -c '[ "$(bash -lc "printenv CLAUDE_CONFIG_DIR")" = "/var/lib/claude-code" ]'

reportResults
