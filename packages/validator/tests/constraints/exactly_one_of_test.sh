#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_exactly_one_of() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [{exactly_one_of: [from, to]}]'
  local error=".: Exactly one is required: 'from', 'to'"

  bashunit::data_set '{from: 1, other: 2}' "${schema}"
  bashunit::data_set '{to: 1}' "${schema}"
  bashunit::data_set '{from: 1, to: 2}' "${schema}" "${error}"
  bashunit::data_set '{other: 1}' "${schema}" "${error}"

  # Like `required`, a key counts whatever its value.
  bashunit::data_set '{from: null}' "${schema}"
  bashunit::data_set '{from: null, to: false}' "${schema}" "${error}"
  bashunit::data_set '{from: null, to: null}' "${schema}" "${error}"

  # Only a map has keys.
  bashunit::data_set 'null' "${schema}" "${error}"
  bashunit::data_set '[from]' "${schema}" "${error}"
}

# @data_provider provider_wrong_arguments
function test_exactly_one_of_needs_a_list_of_arguments() {
  validator::assert_validation_fails '{from: 1}' "${1}" "Constraint 'exactly_one_of' needs a list of arguments."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [exactly_one_of]'
  bashunit::data_set 'constraints: [{exactly_one_of: from}]'
  bashunit::data_set 'constraints: [{exactly_one_of: []}]'
}
