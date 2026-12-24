#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_min_length() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [{min_length: 3}]'
  local error=".: Length should be at least 3"

  # Characters, not bytes.
  bashunit::data_set '"abc"' "${schema}"
  bashunit::data_set '"日本語"' "${schema}"
  bashunit::data_set '"ab"' "${schema}" "${error}"
  bashunit::data_set '""' "${schema}" "${error}"
  bashunit::data_set '""' 'constraints: [{min_length: 0}]'

  # The items of a list, the keys of a map.
  bashunit::data_set '[1, 2, 3]' "${schema}"
  bashunit::data_set '[abc]' "${schema}" "${error}"
  bashunit::data_set '{a: 1, b: 2, c: 3}' "${schema}"
  bashunit::data_set '{abc: 1}' "${schema}" "${error}"

  # Other values have no length: type checks them.
  bashunit::data_set '"12"' "${schema}" "${error}"
  bashunit::data_set '12' "${schema}"
  bashunit::data_set 'true' "${schema}"

  # Null is up to not_null.
  bashunit::data_set 'null' "${schema}"
  bashunit::data_set 'null' 'constraints: [not_null, {min_length: 3}]' ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_min_length_needs_a_count() {
  validator::assert_validation_fails 'x' "${1}" "Constraint 'min_length' needs an integer, 0 or more."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [min_length]'
  bashunit::data_set 'constraints: [{min_length: }]'
  bashunit::data_set 'constraints: [{min_length: -1}]'
  bashunit::data_set 'constraints: [{min_length: 1.5}]'
  bashunit::data_set 'constraints: [{min_length: "3"}]'
  bashunit::data_set 'constraints: [{min_length: [3]}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{min_length: x}]}}'
}
