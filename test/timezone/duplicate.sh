#!/bin/bash
# Ensures that a second run with another time zone replaces what the first set, as NOTES.md
# describes, in both files the Feature writes.
#
# The CLI installs first with the first proposal other than the default (TIMEZONE, Asia/Tokyo) and
# last with the default (TIMEZONE__DEFAULT, Etc/UTC).
#
# The command strings passed to 'bash -c' are single-quoted so that '$' reaches the nested shell
# unexpanded, which is what SC2016 warns about.
# shellcheck disable=SC2016
set -e

# shellcheck source=/dev/null
source 'dev-container-features-test-lib'

# Guards the premise of this test: with the same value twice, the CLI runs install.sh only once.
check 'the two installations used different time zones' bash -c '[ "${TIMEZONE}" = "Asia/Tokyo" ] && [ "${TIMEZONE__DEFAULT}" = "Etc/UTC" ]'
check '/etc/localtime points at the later zone' bash -c '[ "$(readlink /etc/localtime)" = "/usr/share/zoneinfo/Etc/UTC" ]'
check '/etc/timezone names the later zone' bash -c '[ "$(cat /etc/timezone)" = "Etc/UTC" ]'
check 'date reports the later zone' bash -c '[ "$(date +%Z)" = "UTC" ]'

reportResults
