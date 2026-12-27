#!/bin/bash
# Ensures that the version option installs exactly that version rather than the latest one, and that
# a leading 'v' (scenarios.json passes 'v0.179.0') is accepted and stripped. The scenario runs as
# root on a bare Debian image, which lacks curl, so that installing the dependencies is also
# exercised with an option set.
#
# The command string passed to 'bash -c' is single-quoted so that '$' reaches the nested shell
# unexpanded, which is what SC2016 warns about.
# shellcheck disable=SC2016
set -e

# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

check 'codex reports the pinned version' bash -c '[ "$(HOME="$(mktemp -d)" codex --version)" = "codex-cli 0.179.0" ]'

reportResults
