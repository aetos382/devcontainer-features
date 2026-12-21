#!/bin/bash
# Ensures that a second run with another locale adds to what the first generated instead of
# replacing it, while the system default follows the later run, as NOTES.md describes.
#
# The CLI installs first with the first proposal other than the default (LOCALE, ja_JP) and last
# with the default (LOCALE__DEFAULT, en_US).
#
# The command strings passed to 'bash -c' are single-quoted so that '$' reaches the nested shell
# unexpanded, which is what SC2016 warns about.
# shellcheck disable=SC2016
set -e

# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

# Guards the premise of this test: with the same value twice, the CLI runs install.sh only once.
check 'the two installations used different locales' bash -c '[ "${LOCALE}" = "ja_JP" ] && [ "${LOCALE__DEFAULT}" = "en_US" ]'
check 'the first locale is still registered' bash -c 'grep -qFx "ja_JP.UTF-8 UTF-8" /etc/locale.gen'
check 'the second locale is registered' bash -c 'grep -qFx "en_US.UTF-8 UTF-8" /etc/locale.gen'
check 'no locale is registered twice' bash -c '[ -z "$(grep -v "^#" /etc/locale.gen | grep . | sort | uniq -d)" ]'
check 'both locales are generated' bash -c 'set -o pipefail; locale -a | grep -qFx "ja_JP.utf8" && locale -a | grep -qFx "en_US.utf8"'
check 'update-locale recorded the later LANG' bash -c 'grep -qFx "LANG=en_US.UTF-8" /etc/default/locale'
check 'LANG of a login shell is the later one' bash -c '[ "$(bash -lc "printenv LANG")" = "en_US.UTF-8" ]'

reportResults
