#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_max_length() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [{max_length: 3}]'
  local error=".: Length should be at most 3"

  # Characters, not bytes.
  bashunit::data_set '"abc"' "${schema}"
  bashunit::data_set '"日本語"' "${schema}"
  bashunit::data_set '"abcd"' "${schema}" "${error}"
  bashunit::data_set '""' "${schema}"

  # The items of a list, the keys of a map.
  bashunit::data_set '[1, 2, 3]' "${schema}"
  bashunit::data_set '[1, 2, 3, 4]' "${schema}" "${error}"
  bashunit::data_set '{a: 1, b: 2, c: 3}' "${schema}"
  bashunit::data_set '{a: 1, b: 2, c: 3, d: 4}' "${schema}" "${error}"
  bashunit::data_set '[]' 'constraints: [{max_length: 0}]'
  bashunit::data_set '[a]' 'constraints: [{max_length: 0}]' ".: Length should be at most 0"

  # Other values have no length: type checks them.
  bashunit::data_set '"1234"' "${schema}" "${error}"
  bashunit::data_set '1234' "${schema}"

  # Null is up to not_null.
  bashunit::data_set 'null' "${schema}"
  bashunit::data_set 'null' 'constraints: [not_null, {max_length: 3}]' ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_max_length_needs_a_count() {
  validator::assert_validation_fails 'x' "${1}" "Constraint 'max_length' needs an integer, 0 or more."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [max_length]'
  bashunit::data_set 'constraints: [{max_length: }]'
  bashunit::data_set 'constraints: [{max_length: -1}]'
  bashunit::data_set 'constraints: [{max_length: 1.5}]'
  bashunit::data_set 'constraints: [{max_length: "3"}]'
  bashunit::data_set 'constraints: [{max_length: [3]}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{max_length: x}]}}'
}
