#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  require validator
}

# @data_provider provider_values
function test_type() {
  validator::assert_validation_errors "$@"
}

function provider_values() {
  bashunit::data_set '"a"' 'constraints: [{type: string}]'
  bashunit::data_set '1' 'constraints: [{type: string}]' ".: Should be of type: 'string'"
  # YAML 1.2: neither a boolean nor a date.
  bashunit::data_set 'yes' 'constraints: [{type: string}]'
  bashunit::data_set '2024-01-01' 'constraints: [{type: string}]'
  bashunit::data_set '"1"' 'constraints: [{type: integer}]' ".: Should be of type: 'integer'"

  bashunit::data_set '1' 'constraints: [{type: integer}]'
  # The data goes through JSON, where 1.0 is 1.
  bashunit::data_set '1.0' 'constraints: [{type: integer}]'
  bashunit::data_set '1.5' 'constraints: [{type: integer}]' ".: Should be of type: 'integer'"

  bashunit::data_set '1' 'constraints: [{type: number}]'
  bashunit::data_set '1.5' 'constraints: [{type: number}]'
  bashunit::data_set 'true' 'constraints: [{type: number}]' ".: Should be of type: 'number'"
  # YAML's special floats.
  bashunit::data_set '.inf' 'constraints: [{type: number}]'
  bashunit::data_set '.nan' 'constraints: [{type: number}]'
  bashunit::data_set '-.inf' 'constraints: [{type: integer}]' ".: Should be of type: 'integer'"
  bashunit::data_set '"~.inf"' 'constraints: [{type: number}]' ".: Should be of type: 'number'"

  bashunit::data_set 'false' 'constraints: [{type: boolean}]'
  bashunit::data_set '"true"' 'constraints: [{type: boolean}]' ".: Should be of type: 'boolean'"

  bashunit::data_set '{a: 1}' 'constraints: [{type: map}]'
  bashunit::data_set '[a]' 'constraints: [{type: map}]' ".: Should be of type: 'map'"
  bashunit::data_set '[]' 'constraints: [{type: list}]'
  bashunit::data_set '{}' 'constraints: [{type: list}]' ".: Should be of type: 'list'"

  # One of several.
  bashunit::data_set '"a"' 'constraints: [{type: [integer, string]}]'
  bashunit::data_set '1' 'constraints: [{type: [integer, string]}]'
  bashunit::data_set '[]' 'constraints: [{type: [integer, string]}]' ".: Should be of type: 'integer', 'string'"

  # Null is up to not_null.
  bashunit::data_set 'null' 'constraints: [{type: string}]'
  bashunit::data_set 'null' 'constraints: [not_null, {type: string}]' ".: Value should not be null"
}

# @data_provider provider_wrong_arguments
function test_type_needs_type_names() {
  validator::assert_validation_fails 'x' "${1}" \
    "Constraint 'type' needs a type name, or a list of them: string, integer, number, boolean, map, list."
}

function provider_wrong_arguments() {
  bashunit::data_set 'constraints: [type]'
  bashunit::data_set 'constraints: [{type: }]'
  bashunit::data_set 'constraints: [{type: strng}]'
  bashunit::data_set 'constraints: [{type: [string, strng]}]'
  bashunit::data_set 'constraints: [{type: []}]'
  bashunit::data_set 'constraints: [{type: 1}]'
  bashunit::data_set 'constraints: [{type: {string: true}}]'
  bashunit::data_set 'constraints: [{type: "str*"}]'
  # Even when the data has nothing to check there.
  bashunit::data_set 'properties: {a: {constraints: [{type: strng}]}}'
}
