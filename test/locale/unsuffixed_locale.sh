#!/bin/bash
# Ensures that a locale which /usr/share/i18n/SUPPORTED lists only under its plain name is accepted.
# Most locales are listed with the codeset in the name ("ja_JP.UTF-8 UTF-8"), but one with a single
# encoding is not: the file has "aa_ER UTF-8" and no "aa_ER.UTF-8" line.
set -e

# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

check 'aa_ER.UTF-8 is a generated locale' bash -c 'set -o pipefail; locale -a | grep -qFx "aa_ER.utf8"'
check 'update-locale recorded LANG' grep -qFx 'LANG=aa_ER.UTF-8' /etc/default/locale

reportResults
