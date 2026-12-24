#!/usr/bin/env bash

require ./assertions

# Runs an assertion in a subshell so its failure never reaches the real
# counters, and prints "<passed> <failed>" as recorded by that run. By default
# bashunit skips every assertion after the first failure of a test, which would
# hide a stray pass: turn that off inside the subshell.
function count_assertions() {
  (
    export BASHUNIT_STOP_ON_ASSERTION_FAILURE=false
    local passed_before failed_before
    passed_before="$(bashunit::state::get_assertions_passed)"
    failed_before="$(bashunit::state::get_assertions_failed)"

    "$@" > /dev/null

    echo "$(($(bashunit::state::get_assertions_passed) - passed_before))" \
      "$(($(bashunit::state::get_assertions_failed) - failed_before))"
  )
}

function test_assert_errors_contains_fails_once_on_a_wrong_message() {
  local errors='- path: foo
  message: Value should not be null'

  local counts
  counts="$(count_assertions validator::assert_errors_contains "${errors}" "foo" "another message")"

  # One pass for the valid YAML, one failure, and no pass for the mismatch.
  assert_same "1 1" "${counts}"
}

function test_assert_errors_contains_fails_once_on_a_missing_path() {
  local errors='- path: foo
  message: Value should not be null'

  local counts
  counts="$(count_assertions validator::assert_errors_contains "${errors}" "bar")"

  assert_same "1 1" "${counts}"
}

function test_assert_errors_contains_passes_on_a_matching_message() {
  local errors='- path: foo
  message: Value should not be null'

  local counts
  counts="$(count_assertions validator::assert_errors_contains "${errors}" "foo" "Value should not be null")"

  assert_same "2 0" "${counts}"
}

# @data_provider provider_validation_assertions
function test_validation_assertions_pass_or_fail() {
  assert_same "${1}" "$(count_assertions "${@:2}" 2> /dev/null)"
}

# "<passed> <failed>", then the assertion.
function provider_validation_assertions() {
  local schema='properties: {a: {constraints: [not_null]}}'
  local errors=validator::assert_validation_errors fails=validator::assert_validation_fails

  bashunit::data_set "1 0" "${errors}" 'a: 1' "${schema}"
  bashunit::data_set "0 1" "${errors}" 'a: ' "${schema}"
  bashunit::data_set "1 0" "${errors}" 'a: ' "${schema}" "a: Value should not be null"
  bashunit::data_set "0 1" "${errors}" 'a: 1' "${schema}" "a: Value should not be null"
  # No errors here either, but the validation didn't run.
  bashunit::data_set "0 1" "${errors}" 'a: 1' 'constraints: [nope]'

  bashunit::data_set "2 0" "${fails}" 'a: 1' 'constraints: [nope]' "unknown constraint 'nope'"
  bashunit::data_set "1 1" "${fails}" 'a: 1' 'constraints: [nope]' "another message"
  bashunit::data_set "0 2" "${fails}" 'a: ' "${schema}" "Value should not be null"
}
