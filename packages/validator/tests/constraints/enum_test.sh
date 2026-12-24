#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_enum() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  local schema='constraints: [{enum: [block, accept]}]'
  local error=".: Should be one of: 'block', 'accept'"

  bashunit::data_set 'block' "${schema}"
  bashunit::data_set 'accept' "${schema}"
  bashunit::data_set 'nope' "${schema}" "${error}"
  bashunit::data_set '""' "${schema}" "${error}"

  # yq's == would take these for patterns.
  bashunit::data_set '"acc*"' "${schema}" "${error}"
  bashunit::data_set 'nope' 'constraints: [{enum: ["*"]}]' ".: Should be one of: '*'"

  # Types count, and only strings are quoted in the message.
  bashunit::data_set '1' 'constraints: [{enum: [1, 2]}]'
  bashunit::data_set '"1"' 'constraints: [{enum: [1, 2]}]' ".: Should be one of: 1, 2"

  # Null is up to not_null.
  bashunit::data_set 'null' "${schema}"
  bashunit::data_set 'null' 'constraints: [not_null, {enum: [block, accept]}]' ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_enum_needs_a_list_of_arguments() {
  validator::assert_validation_fails 'x' "${1}" "Constraint 'enum' needs a list of arguments."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [enum]'
  bashunit::data_set 'constraints: [{enum: }]'
  bashunit::data_set 'constraints: [{enum: a}]'
  bashunit::data_set 'constraints: [{enum: []}]'
  bashunit::data_set 'constraints: [{enum: {a: 1}}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{enum: a}]}}'
}
