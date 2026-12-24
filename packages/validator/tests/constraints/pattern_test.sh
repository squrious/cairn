#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_pattern() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema="constraints: [{pattern: '^[a-z][a-z0-9-]*$'}]"
  local error=".: Should match '^[a-z][a-z0-9-]*$'"

  bashunit::data_set 'web-1' "${schema}"
  bashunit::data_set 'Web' "${schema}" "${error}"
  bashunit::data_set '""' "${schema}" "${error}"
  # Not anchored unless the pattern says so.
  bashunit::data_set 'a1b' "constraints: [{pattern: '[0-9]'}]"
  bashunit::data_set 'ab' "constraints: [{pattern: '[0-9]'}]" ".: Should match '[0-9]'"
  # Backslashes reach the regular expression as written.
  bashunit::data_set '"12"' "constraints: [{pattern: '^\\d+$'}]"
  bashunit::data_set '"1a"' "constraints: [{pattern: '^\\d+$'}]" ".: Should match '^\\d+$'"

  # Only strings: type checks the rest.
  bashunit::data_set '12' "${schema}"
  bashunit::data_set '[Web]' "${schema}"

  # Null is up to not_null.
  bashunit::data_set 'null' "${schema}"
  bashunit::data_set 'null' "constraints: [not_null, {pattern: 'a'}]" ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_pattern_needs_a_regular_expression() {
  validator::assert_validation_fails 'x' "${1}" "Constraint 'pattern' needs a regular expression."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [pattern]'
  bashunit::data_set 'constraints: [{pattern: }]'
  bashunit::data_set 'constraints: [{pattern: 1}]'
  bashunit::data_set 'constraints: [{pattern: [a]}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{pattern: [a]}]}}'
}

# The error shows the constraint as written.
# @data_provider provider_invalid_regular_expressions
function test_an_invalid_regular_expression_fails_on_a_string() {
  validator::assert_validation_fails 'x' "constraints: [{pattern: '${1}'}]" \
    "Failed to evaluate constraint '{\"pattern\":\"${1}\"}' at '.'."
}

function provider_invalid_regular_expressions() {
  bashunit::data_set '['
  bashunit::data_set '~['
}
