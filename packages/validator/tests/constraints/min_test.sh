#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_min() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [{min: 1}]'
  local error=".: Should be at least 1"

  bashunit::data_set '1' "${schema}"
  bashunit::data_set '80' "${schema}"
  bashunit::data_set '1.5' "${schema}"
  bashunit::data_set '0' "${schema}" "${error}"
  bashunit::data_set '0.5' "${schema}" "${error}"
  bashunit::data_set '-3' "${schema}" "${error}"
  bashunit::data_set '-1.5' 'constraints: [{min: -1.5}]'
  bashunit::data_set '-2' 'constraints: [{min: -1.5}]' ".: Should be at least -1.5"
  # Nothing is more than .inf, and .nan is no amount.
  bashunit::data_set '.inf' "${schema}"
  bashunit::data_set '+.Inf' "${schema}"
  bashunit::data_set '-.inf' "${schema}" "${error}"
  bashunit::data_set '.nan' "${schema}" "${error}"
  bashunit::data_set '-.inf' 'constraints: [{min: -.inf}]'
  bashunit::data_set '1' 'constraints: [{min: .inf}]' ".: Should be at least inf"

  # Only numbers: type checks the rest.
  bashunit::data_set '"0"' "${schema}"
  bashunit::data_set '[0]' "${schema}"
  bashunit::data_set 'false' "${schema}"

  # Null is up to not_null.
  bashunit::data_set 'null' "${schema}"
  bashunit::data_set 'null' 'constraints: [not_null, {min: 1}]' ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_min_needs_a_number() {
  validator::assert_validation_fails 'x' "${1}" "Constraint 'min' needs a number."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [min]'
  bashunit::data_set 'constraints: [{min: }]'
  bashunit::data_set 'constraints: [{min: "1"}]'
  bashunit::data_set 'constraints: [{min: [1]}]'
  bashunit::data_set 'constraints: [{min: true}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{min: x}]}}'
}
