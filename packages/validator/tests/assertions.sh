#!/usr/bin/env bash

# The assertions of the package's own tests, on top of the public ones.

require validator/bashunit/assertions

# validator::assert_validation_fails <data> <schema> <log>
#
# Checks that the validation can't run, and logs an error starting with `log`.
function validator::assert_validation_fails() {
  local code=0 output
  output="$(validator::validate_node "${1}" "${2}" 2>&1)" || code=$?

  assert_equals 1 "${code}"
  assert_contains "validator: error: ${3}" "${output}"
}
