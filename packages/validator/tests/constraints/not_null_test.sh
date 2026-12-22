#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_not_null() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [not_null]'
  local error=".: Value should not be null"

  bashunit::data_set 'null' "${schema}" "${error}"
  bashunit::data_set '~' "${schema}" "${error}"
  # An empty document is null.
  bashunit::data_set '' "${schema}" "${error}"

  # Empty or false, but not null.
  bashunit::data_set '""' "${schema}"
  bashunit::data_set 'false' "${schema}"
  bashunit::data_set '0' "${schema}"
  bashunit::data_set '[]' "${schema}"
  bashunit::data_set '{}' "${schema}"

  # Nothing after the colon: no arguments.
  bashunit::data_set 'x' 'constraints: [{not_null: }]'
}

function test_not_null_takes_no_arguments() {
  validator::assert_validation_fails 'x' 'constraints: [{not_null: [a]}]' "Constraint 'not_null' takes no arguments."
}
