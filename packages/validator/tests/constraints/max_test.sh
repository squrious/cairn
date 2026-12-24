#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_max() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [{max: 65535}]'
  local error=".: Should be at most 65535"

  bashunit::data_set '65535' "${schema}"
  bashunit::data_set '-1' "${schema}"
  bashunit::data_set '0.5' "${schema}"
  bashunit::data_set '65536' "${schema}" "${error}"
  bashunit::data_set '65535.5' "${schema}" "${error}"
  bashunit::data_set '0.5' 'constraints: [{max: 0.5}]'
  bashunit::data_set '0.6' 'constraints: [{max: 0.5}]' ".: Should be at most 0.5"
  # Nothing is less than -.inf, and .nan is no amount.
  bashunit::data_set '-.inf' "${schema}"
  bashunit::data_set '-.Inf' "${schema}"
  bashunit::data_set '.inf' "${schema}" "${error}"
  bashunit::data_set '.nan' "${schema}" "${error}"
  bashunit::data_set '.inf' 'constraints: [{max: .inf}]'
  bashunit::data_set '1' 'constraints: [{max: -.inf}]' ".: Should be at most -inf"

  # Only numbers: type checks the rest.
  bashunit::data_set '"70000"' "${schema}"
  bashunit::data_set '[70000]' "${schema}"
  bashunit::data_set 'true' "${schema}"

  # Null is up to not_null.
  bashunit::data_set 'null' "${schema}"
  bashunit::data_set 'null' 'constraints: [not_null, {max: 65535}]' ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_max_needs_a_number() {
  validator::assert_validation_fails 'x' "${1}" "Constraint 'max' needs a number."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [max]'
  bashunit::data_set 'constraints: [{max: }]'
  bashunit::data_set 'constraints: [{max: "1"}]'
  bashunit::data_set 'constraints: [{max: [1]}]'
  bashunit::data_set 'constraints: [{max: true}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{max: x}]}}'
}
