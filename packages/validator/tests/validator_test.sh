#!/usr/bin/env bash

require validator/tests/assertions

function set_up() {
  # BASHUNIT_DEV_LOG is empty unless set in the environment
  [[ -z "${BASHUNIT_DEV_LOG:-}" ]] || echo '' > "${BASHUNIT_DEV_LOG:-}"
  require validator

  TMP="$(bashunit::temp_dir)"
}

function test_validation_fails() {
  local data; data="$(cat <<'EOF'
foo: null
bar: "invalid"
nested: 
  a: null
excl_a: null
excl_b: null
EOF
  )"

  local schema; schema="$( cat <<'EOF'
constraints: 
  - validate: |+
      [.excl_a, .excl_b] 
      | map (. != null) 
      | unique 
      | length == 2
    message: "'excl_a' and 'excl_b' are mutually exclusive"
properties: 
  foo: 
    constraints: 
      - not_null
  bar: 
    constraints: 
      - validate: |
          [.] - ["choice1", "choice2"] | length == 0
        message: "Should be either 'choice1' or 'choice2'"
      - not_null
  nested: 
    constraints: 
      - validate: has("b")
        message: "'b' is required"
    properties: 
        a:
            constraints: 
              - not_null

EOF
  )"


  local errors
  errors="$(validator::validate_node "${data}" "${schema}")"
  assert_successful_code

  validator::is_valid "${errors}"
  assert_unsuccessful_code

  validator::assert_errors_contains "${errors}" "." "'excl_a' and 'excl_b' are mutually exclusive"
  validator::assert_errors_contains "${errors}" "foo" "Value should not be null"
  validator::assert_errors_contains "${errors}" "bar" "Should be either 'choice1' or 'choice2'"
  validator::assert_errors_contains "${errors}" "nested" "'b' is required"
  validator::assert_errors_contains "${errors}" "nested.a" "Value should not be null"
}

function test_valid_data_gives_an_empty_list() {
  local errors code=0
  errors="$(validator::validate_node 'name: web' 'properties: {name: {constraints: [not_null]}}')"

  assert_equals "[]" "${errors}"
  validator::is_valid "${errors}" || code=$?
  assert_equals 0 "${code}"
}

function test_is_valid_fails_for_an_empty_string() {
  local code=0
  validator::is_valid "" || code=$?

  assert_equals 1 "${code}"
}

# --- Constraints ---

# @data_provider provider_unknown_constraints
function test_an_unknown_constraint_is_an_error() {
  validator::assert_validation_fails "$@"
}

function provider_unknown_constraints() {
  bashunit::data_set 'x' 'constraints: [not_nul]' "unknown constraint 'not_nul'"
  bashunit::data_set 'x' 'constraints: [""]' "unknown constraint ''"
  bashunit::data_set 'x' 'constraints: ["enu*"]' "unknown constraint 'enu*'"
  bashunit::data_set 'x' 'constraints: [{nope: [a]}]' "unknown constraint 'nope'"
  bashunit::data_set 'x' 'constraints: [{nope: , message: m}]' "unknown constraint 'nope'"
  # Wherever it is, and even when the data has nothing to check there.
  bashunit::data_set 'x' 'constraints: [not_null, {validate: "true", message: m}, not_nul]' "unknown constraint 'not_nul'"
  bashunit::data_set 'y: 1' 'properties: {x: {constraints: [not_nul]}}' "unknown constraint 'not_nul'"
}

# @data_provider provider_malformed_constraints
function test_a_malformed_constraint_is_an_error() {
  validator::assert_validation_fails 'x' "$@"
}

function provider_malformed_constraints() {
  bashunit::data_set 'constraints: [3]' "Constraint type '!!int' not handled."
  bashunit::data_set 'constraints: [null]' "Constraint type '!!null' not handled."
  bashunit::data_set 'constraints: [[not_null]]' "Constraint type '!!seq' not handled."

  local required="'validate' and 'message' are required."
  bashunit::data_set 'constraints: [{validate: "true"}]' \
    "Invalid constraint provided: '{\"validate\":\"true\"}'. ${required}"
  bashunit::data_set 'constraints: [{message: m}]' \
    "Invalid constraint provided: '{\"message\":\"m\"}'. ${required}"
  bashunit::data_set 'constraints: [{validate: "true", message: }]' \
    "Invalid constraint provided: '{\"validate\":\"true\",\"message\":null}'. ${required}"

  # A forgotten dash.
  bashunit::data_set $'constraints:\n  - enum: [a]\n    not_null:' \
    "Several constraints in one item of the list: '{\"enum\":[\"a\"],\"not_null\":null}'."
  bashunit::data_set 'constraints: [{validate: "true", message: m, enum: [a]}]' "Several constraints in one item"
}

# @data_provider provider_false_results
function test_only_a_single_false_result_is_an_error() {
  validator::assert_validation_errors "$@"
}

function provider_false_results() {
  bashunit::data_set '[1, -1]' 'constraints: [{validate: ".[] | . > 0", message: m}]'
  bashunit::data_set '[]' 'constraints: [{validate: ".[]", message: m}]'
  bashunit::data_set 'x' 'constraints: [{validate: "null", message: m}]'
  bashunit::data_set '[-1]' 'constraints: [{validate: ".[] | . > 0", message: m}]' ".: m"
}

function test_an_expression_may_hold_quotes_escapes_and_comments() {
  # shellcheck disable=SC2016 # yq expressions
  local schema='constraints:
  - validate: test("^x\d+\.y$") # a digit
    message: regex
  - validate: |
      "\(.)" == "x1.y" # interpolated
    message: interpolation'

  validator::assert_validation_errors 'x1.y' "${schema}"
  validator::assert_validation_errors 'nope' "${schema}" $'.: regex\n.: interpolation'
}

# @data_provider provider_failing_expressions
function test_a_failing_expression_names_the_constraint_and_its_path() {
  validator::assert_validation_fails "$@"
}

function provider_failing_expressions() {
  bashunit::data_set 'a: 1' 'properties: {a: {constraints: [not_null, {validate: "foo(.)", message: m}]}}' \
    "Failed to evaluate constraint '{\"validate\":\"foo(.)\",\"message\":\"m\"}' at 'a'."
  bashunit::data_set 'a: {b: 1}' 'constraints: [{validate: ".a > 3", message: m}]' \
    "Failed to evaluate constraint '{\"validate\":\".a > 3\",\"message\":\"m\"}' at '.'."
  bashunit::data_set '[1]' 'items: {constraints: [{validate: "foo(.)", message: m}]}' \
    "Failed to evaluate constraint '{\"validate\":\"foo(.)\",\"message\":\"m\"}' at '*'."
}

function test_a_constraint_does_not_change_the_data_of_the_next() {
  # In yq, reading the missing .b creates it, and `b` would then be checked.
  local schema='constraints: [{validate: "[.a, .b] | length == 2", message: m}]
allow_extra_keys: true
properties: {b: {constraints: [not_null]}}'

  validator::assert_validation_errors 'a: 1' "${schema}"
}

function test_each_constraint_has_its_own_arguments() {
  validator::assert_validation_errors '{a: x, b: x}' \
    'properties: {a: {constraints: [{enum: [x]}]}, b: {constraints: [{enum: [y]}]}}' "b: Should be one of: 'y'"
}

# --- Messages ---

# @data_provider provider_messages
function test_a_built_in_may_have_its_own_message() {
  validator::assert_validation_errors "$@"
}

function provider_messages() {
  local schema='constraints:
  - not_null:
    message: say which protocol to use
  - enum: [tcp, udp]
    message: "unsupported, use {args}"'

  bashunit::data_set 'tcp' "${schema}"
  bashunit::data_set 'null' "${schema}" ".: say which protocol to use"
  bashunit::data_set 'icmp' "${schema}" ".: unsupported, use 'tcp', 'udp'"
  # One argument, not a list.
  bashunit::data_set 'ab' 'constraints: [{min_length: 3, message: "{args} or more"}]' ".: 3 or more"
  # The order of the keys doesn't matter.
  bashunit::data_set 'b' 'constraints: [{message: m, enum: [a]}]' ".: m"
  # An empty message is no message.
  bashunit::data_set 'null' 'constraints: [{not_null: , message: }]' ".: Value should not be null"
  # It holds for its constraint only.
  bashunit::data_set '{a: , b: }' \
    'properties: {a: {constraints: [{not_null: , message: mine}]}, b: {constraints: [not_null]}}' \
    $'a: mine\nb: Value should not be null'
}

# @data_provider provider_wrong_arguments_with_a_message
function test_a_message_does_not_hide_wrong_arguments() {
  validator::assert_validation_fails 'x' "$@"
}

function provider_wrong_arguments_with_a_message() {
  bashunit::data_set 'constraints: [{enum: , message: m}]' "Constraint 'enum' needs a list of arguments."
  bashunit::data_set 'constraints: [{not_null: [a], message: m}]' "Constraint 'not_null' takes no arguments."
  bashunit::data_set 'constraints: [{min_length: a, message: m}]' "Constraint 'min_length' needs an integer, 0 or more."
}

function test_a_message_is_printed_as_written() {
  # shellcheck disable=SC2016 # nothing here must expand
  local message='a \(.x) "b" <c> & $d é: #'

  local errors
  errors="$(message="${message}" yq -n '{"constraints": [{"validate": "false", "message": strenv(message)}]}' \
    | { validator::validate_node 'x: 1' "$(cat)"; })"

  assert_same "${message}" "$(yq '.[0].message' <<< "${errors}")"
}

# --- Schema nodes ---

# @data_provider provider_wrong_schemas
function test_a_mistake_in_the_schema_is_an_error() {
  validator::assert_validation_fails "$@"
}

# With data that has nothing to check there too: the schema is always read whole.
function provider_wrong_schemas() {
  bashunit::data_set 'a: 1' 'not_null' "The schema of '.' must be a map, not '\"not_null\"'."
  bashunit::data_set 'a: 1' 'properties: {a: not_null}' "The schema of 'a' must be a map, not '\"not_null\"'."
  bashunit::data_set 'a: 1' 'properties: {a: {properties: {b: [not_null]}}}' \
    "The schema of 'a.b' must be a map, not '[\"not_null\"]'."
  bashunit::data_set 'b: 1' 'properties: {a: false}' "The schema of 'a' must be a map, not 'false'."
  bashunit::data_set '[]' 'items: not_null' "The schema of '*' must be a map, not '\"not_null\"'."

  bashunit::data_set 'a: 1' 'propertes: {a: }' "The schema of '.' has an unknown key: 'propertes'."
  bashunit::data_set 'a: 1' 'properties: {a: {requird: true}}' "The schema of 'a' has an unknown key: 'requird'."
  bashunit::data_set 'b: 1' 'properties: {a: {constraint: [not_null]}}' "The schema of 'a' has an unknown key: 'constraint'."
  bashunit::data_set '{}' 'properties: {ports: {items: {requird: true}}}' "The schema of 'ports.*' has an unknown key: 'requird'."

  bashunit::data_set 'null' 'constraints: not_null' "'constraints' must be a list, not '\"not_null\"'."
  bashunit::data_set 'x' 'constraints: {validate: "true", message: m}' \
    "'constraints' must be a list, not '{\"validate\":\"true\",\"message\":\"m\"}'."
  bashunit::data_set 'x' 'constraints: false' "'constraints' must be a list, not 'false'."
  bashunit::data_set 'y: 1' 'properties: {x: {constraints: not_null}}' "'constraints' must be a list, not '\"not_null\"'."

  bashunit::data_set 'a: 1' 'properties: a' "'properties' must be a map, not '\"a\"'."
  bashunit::data_set 'a: 1' 'properties: [a]' "'properties' must be a map, not '[\"a\"]'."
  bashunit::data_set 'b: 1' '{constraints: [not_null], properties: {a: {properties: [b]}}}' \
    "'properties' must be a map, not '[\"b\"]'."
  bashunit::data_set '[]' '{items: , properties: {a: }}' "The schema of '.' has both 'items' and 'properties'."

  bashunit::data_set 'a: 1' 'properties: {a: {required: "yes"}}' "'required' must be true or false, not '\"yes\"'."
  bashunit::data_set 'a: 1' 'required: true' "The root can't be 'required': it has no parent."
  bashunit::data_set '[]' 'items: {required: true}' "'*' can't be 'required': only a property can."

  bashunit::data_set 'a: 1' '{allow_extra_keys: "true", properties: {a: }}' \
    "'allow_extra_keys' must be true or false, not '\"true\"'."
  bashunit::data_set 'a: 1' '{allow_extra_keys: [a]}' "'allow_extra_keys' must be true or false, not '[\"a\"]'."
}

# Empty in YAML is null.
#
# @data_provider provider_empty_schemas
function test_an_empty_part_of_a_schema_checks_nothing() {
  validator::assert_validation_errors 'a: 1' "$@"
}

function provider_empty_schemas() {
  bashunit::data_set 'constraints:'
  bashunit::data_set 'constraints: []'
  bashunit::data_set 'properties:'
  bashunit::data_set $'properties:\n  a:'
}

function test_schema_keys_starting_with_x_are_free() {
  local schema='x-port: &port {constraints: [not_null]}
properties: {http: *port, https: {<<: *port, x-note: [any, thing]}}'

  validator::assert_validation_errors '{http: , https: }' "${schema}" \
    $'http: Value should not be null\nhttps: Value should not be null'
}

function test_a_schema_node_may_be_reused_with_an_alias() {
  validator::assert_validation_errors '{a: null, b: null}' \
    $'properties:\n  a: &required {constraints: [not_null]}\n  b: *required' \
    $'a: Value should not be null\nb: Value should not be null'
}

# --- Properties ---

# @data_provider provider_properties
function test_properties() {
  validator::assert_validation_errors "$@"
}

function provider_properties() {
  local null="Value should not be null"

  # A missing key has nothing to check, and doesn't stop the next ones.
  bashunit::data_set 'port: null' 'properties: {name: {constraints: [not_null]}, port: {constraints: [not_null]}}' \
    "port: ${null}"
  bashunit::data_set '{"x.y": null, "a b": null}' \
    'properties: {"x.y": {constraints: [not_null]}, "a b": {constraints: [not_null]}}' \
    $'x.y: Value should not be null\na b: Value should not be null'
  # These are keywords of a schema too.
  bashunit::data_set '{items: , properties: {items: }}' \
    'properties:
  items: {constraints: [not_null]}
  properties: {properties: {items: {constraints: [not_null]}}}' \
    $'items: Value should not be null\nproperties.items: Value should not be null'
}

# YAML has floats that JSON hasn't: they are values like any other.
# @data_provider provider_special_floats
function test_the_float_::1::_is_a_value() {
  validator::assert_validation_errors "$@"
}

function provider_special_floats() {
  bashunit::data_set 'port: .inf' 'properties: {port: {constraints: [not_null]}}'
  bashunit::data_set 'port: -.inf' 'properties: {port: {constraints: [{enum: [80]}]}}' \
    "port: Should be one of: 80"
  bashunit::data_set 'port: .nan' 'properties: {name: {required: true}, port: {}}' \
    "name: Key is required"
  bashunit::data_set '[.inf, null]' 'items: {constraints: [not_null]}' \
    "1: Value should not be null"
  bashunit::data_set '{a: .NaN, b: 1}' 'properties: {a: {}}' \
    "b: Unknown key, should be one of: 'a'"
  bashunit::data_set '-.Inf' 'constraints: [{validate: tag == "!!float", message: "not a float"}]'
}

function test_a_special_float_may_come_from_a_merge() {
  validator::assert_validation_errors $'x: &x {k: .inf}\ny: {<<: *x, j: 1}' \
    'properties: {x: {}, y: {properties: {k: {constraints: [{enum: [1]}]}}}}' \
    $'y.j: Unknown key, should be one of: \'k\'\ny.k: Should be one of: 1'
}

# The floats cross JSON as strings with a `~` in front: a string with one stays
# as written.
# @data_provider provider_tilde_strings
function test_the_string_::1::_keeps_its_value() {
  validator::assert_validation_errors "$@"
}

function provider_tilde_strings() {
  bashunit::data_set '"~.inf"' 'constraints: [{enum: ["~.inf"]}, {validate: tag == "!!str", message: "not a string"}]'
  bashunit::data_set '"~~x"' 'constraints: [{enum: ["~~x"]}]'
  bashunit::data_set '"~"' 'constraints: [{enum: ["~"]}]'
  bashunit::data_set '[~, "~"]' 'items: {constraints: [not_null]}' "0: Value should not be null"
}

# They compare as numbers, and read as Go writes them.
# @data_provider provider_special_float_comparisons
function test_the_float_::1::_compares_as_a_number() {
  validator::assert_validation_errors "$@"
}

function provider_special_float_comparisons() {
  local schema='constraints: [{validate: . > 0, message: "not positive"}]'

  bashunit::data_set '.inf' "${schema}"
  bashunit::data_set '-.inf' "${schema}" ".: not positive"
  bashunit::data_set '.nan' "${schema}" ".: not positive"
  bashunit::data_set '.nan' 'constraints: [{validate: . <= 0, message: "positive"}]' ".: positive"
  bashunit::data_set '-.Inf' 'constraints: [{validate: tostring == "-inf", message: m}]'
  bashunit::data_set '+.inf' 'constraints: [{validate: tostring == "inf", message: m}]'
  bashunit::data_set '.NaN' 'constraints: [{validate: tostring == "nan", message: m}]'
}

# The arguments of a built-in cross JSON the same way.
# @data_provider provider_special_float_arguments
function test_an_argument_may_hold_the_float_::2::() {
  validator::assert_validation_errors "$@"
}

function provider_special_float_arguments() {
  bashunit::data_set '.inf' 'constraints: [{enum: [.inf]}]'
  bashunit::data_set '.NaN' 'constraints: [{enum: [.nan]}]'
  bashunit::data_set '-.inf' 'constraints: [{enum: [.inf]}]' ".: Should be one of: inf"
  bashunit::data_set '"~inf"' 'constraints: [{enum: [.inf]}]' ".: Should be one of: inf"
  bashunit::data_set '.inf' 'constraints: [{enum: ["~inf"]}]' ".: Should be one of: '~inf'"
  bashunit::data_set '"~x"' 'constraints: [{enum: ["~x"]}]'
}

# As written: neither encoded nor decoded.
# @data_provider provider_constraints_shown_in_errors
function test_an_error_shows_the_constraint_::1::_as_written() {
  validator::assert_validation_fails 'x' "$@"
}

function provider_constraints_shown_in_errors() {
  bashunit::data_set 'constraints: [{enum: [.inf, -.Inf], not_null: }]' \
    "Several constraints in one item of the list: '{\"enum\":[\".inf\",\"-.Inf\"],\"not_null\":null}'."
  bashunit::data_set 'constraints: [{enum: ["~y"], not_null: }]' \
    "Several constraints in one item of the list: '{\"enum\":[\"~y\"],\"not_null\":null}'."
}

# @data_provider provider_null_maps
function test_a_null_map_skips_its_properties() {
  validator::assert_validation_errors "$@"
}

function provider_null_maps() {
  local schema='properties: {proxy: {properties: {url: {required: true}}}}'

  bashunit::data_set 'proxy: null' "${schema}"
  bashunit::data_set '' "${schema}"
  bashunit::data_set 'null' 'properties: {name: {constraints: [not_null]}}'
  bashunit::data_set 'proxy: null' \
    'properties: {proxy: {constraints: [not_null], properties: {url: {required: true}}}}' \
    "proxy: Value should not be null"
}

# @data_provider provider_data_for_properties
function test_a_node_with_properties_must_be_a_map() {
  validator::assert_validation_errors "$@"
}

function provider_data_for_properties() {
  local schema='properties: {from: {properties: {network: {required: true}}}}'

  bashunit::data_set 'from: db' "${schema}" "from: Should be a map"
  bashunit::data_set 'from: [network]' "${schema}" "from: Should be a map"
  bashunit::data_set 'from: ""' "${schema}" "from: Should be a map"
  bashunit::data_set 'db' "${schema}" ".: Should be a map"
  # With extra keys allowed too, and never without properties.
  bashunit::data_set 'db' '{allow_extra_keys: true, properties: {a: }}' ".: Should be a map"
  bashunit::data_set '[a]' 'constraints: [not_null]'
}

# @data_provider provider_required_properties
function test_required() {
  validator::assert_validation_errors "$@"
}

function provider_required_properties() {
  local schema='properties: {a: {properties: {b: {required: true}}}}'
  bashunit::data_set 'a: {b: 1}' "${schema}"
  bashunit::data_set 'a: {b: null}' "${schema}"
  bashunit::data_set 'a: {}' "${schema}" "a.b: Key is required"
  # The parent is missing too, and nothing requires it.
  bashunit::data_set '{}' "${schema}"

  # Optional by default.
  bashunit::data_set '{}' 'properties: {a: , b: {required: false}, c: {constraints: [not_null]}}'

  # Under the root, with a dot in the key.
  schema='properties: {"a.b": {required: true}}'
  bashunit::data_set '{}' "${schema}" "a.b: Key is required"
  bashunit::data_set '"a.b": 1' "${schema}"

  # A key is never reported by both `required` and not_null.
  schema='properties: {a: {required: true, constraints: [not_null]}}'
  bashunit::data_set '{}' "${schema}" "a: Key is required"
  bashunit::data_set 'a: null' "${schema}" "a: Value should not be null"
  bashunit::data_set 'a: 1' "${schema}"
}

# @data_provider provider_unknown_keys
function test_keys_without_a_property_are_errors() {
  validator::assert_validation_errors "$@"
}

function provider_unknown_keys() {
  local schema='properties: {from: {properties: {network: , host: }}, 80: }'

  bashunit::data_set '{from: {network: a, host: b}, 80: c}' "${schema}"
  bashunit::data_set 'form: 1' "${schema}" "form: Unknown key, should be one of: 'from', '80'"
  bashunit::data_set '{from: {network: a, hots: b, "x y": 1}}' "${schema}" \
    "from.hots: Unknown key, should be one of: 'network', 'host'
from.x y: Unknown key, should be one of: 'network', 'host'"
  # Null has no keys.
  bashunit::data_set 'from: ' "${schema}"
  bashunit::data_set '' "${schema}"
}

# @data_provider provider_extra_keys
function test_allow_extra_keys() {
  validator::assert_validation_errors "$@"
}

function provider_extra_keys() {
  bashunit::data_set '{a: 1, b: 2}' '{allow_extra_keys: true, properties: {a: }}'
  # It holds for its node only.
  bashunit::data_set '{a: {c: 1}, z: 2}' '{allow_extra_keys: true, properties: {a: {properties: {b: }}}}' \
    "a.c: Unknown key, should be one of: 'b'"

  # The default without properties, unless the schema says otherwise.
  bashunit::data_set '{a: 1}' 'constraints: [not_null]'
  bashunit::data_set '{a: {b: 1}}' 'properties: {a: }'
  bashunit::data_set '{a: 1}' 'allow_extra_keys: false' "a: Unknown key"
  bashunit::data_set '{a: 1}' 'properties: {}' "a: Unknown key"
}

# --- Items ---

# @data_provider provider_items
function test_items() {
  validator::assert_validation_errors "$@"
}

function provider_items() {
  local schema='properties: {ports: {items: {constraints: [not_null, {enum: [80, 443]}]}}}'
  bashunit::data_set 'ports: [80, 443]' "${schema}"
  bashunit::data_set 'ports: [80, null, 22, 23]' "${schema}" \
    "ports.1: Value should not be null
ports.2: Should be one of: 80, 443
ports.3: Should be one of: 80, 443"

  # An empty, null or missing list has no elements to check.
  bashunit::data_set 'ports: []' "${schema}"
  bashunit::data_set 'ports: ' "${schema}"
  bashunit::data_set '{}' "${schema}"

  # Nested.
  bashunit::data_set '[[1, a], [b], c]' 'items: {items: {constraints: [{enum: [1]}]}}' \
    "2: Should be a list
0.1: Should be one of: 1
1.0: Should be one of: 1"

  # Maps.
  schema='items:
  constraints: [{exactly_one_of: [from, to]}]
  properties:
    from: {properties: {network: {required: true}}}
    to: '
  bashunit::data_set '[{from: {}}, {}, {to: a, x: b}]' "${schema}" \
    "1: Exactly one is required: 'from', 'to'
2.x: Unknown key, should be one of: 'from', 'to'
0.from.network: Key is required"
  bashunit::data_set '[a]' "${schema}" $'0: Should be a map\n0: Exactly one is required: \'from\', \'to\''
}

# @data_provider provider_data_for_items
function test_a_node_with_items_must_be_a_list() {
  validator::assert_validation_errors "${1}" 'properties: {ports: {items: }}' "${2:-}"
}

function provider_data_for_items() {
  bashunit::data_set 'ports: 80' "ports: Should be a list"
  bashunit::data_set 'ports: {a: 1}' "ports: Should be a list"
  bashunit::data_set 'ports: [1, a, null]'
}

# --- Errors ---

function test_errors_come_in_the_order_of_the_schema() {
  local schema='properties:
  d: {constraints: [not_null]}
  a:
    properties:
      c: {constraints: [not_null]}
      b: {constraints: [not_null]}
    constraints: [{validate: "false", message: on a}]
constraints:
  - {validate: "false", message: first}
  - {validate: "false", message: second}'

  validator::assert_validation_errors '{a: {b: null, c: null}, d: null}' "${schema}" \
    '.: first
.: second
d: Value should not be null
a: on a
a.c: Value should not be null
a.b: Value should not be null'
}

function test_unknown_keys_come_after_the_constraints_of_their_node() {
  validator::assert_validation_errors '{a: null, b: 1}' \
    '{properties: {a: {constraints: [not_null]}}, constraints: [{validate: "false", message: m}]}' \
    ".: m
b: Unknown key, should be one of: 'a'
a: Value should not be null"
}

# @data_provider provider_prefixed_paths
function test_the_path_argument_prefixes_the_paths() {
  assert_same "${4}" "$(validator::validate_node "${1}" "${2}" "${3}" | yq '.[].path')"
}

function provider_prefixed_paths() {
  bashunit::data_set 'a: null' \
    '{constraints: [{validate: "false", message: m}], properties: {a: {constraints: [not_null]}}}' \
    rules.0 $'rules.0\nrules.0.a'
  bashunit::data_set 'form: 1' 'properties: {from: }' rules.0 rules.0.form
  bashunit::data_set '{}' 'properties: {a: {required: true}}' rules.0 rules.0.a
  bashunit::data_set '[null]' 'items: {constraints: [not_null]}' rules rules.0
}

# --- Reading the data and the schema ---

# @data_provider provider_invalid_yaml
function test_invalid_yaml_is_an_error() {
  validator::assert_validation_fails "$@"
}

function provider_invalid_yaml() {
  bashunit::data_set 'a: 1' 'a: [' "Invalid YAML schema provided"
  bashunit::data_set 'a: [' 'constraints: [not_null]' "Invalid YAML data provided"
  # Even when no constraint reads the data.
  bashunit::data_set 'a: [' 'properties: {a: null}' "Invalid YAML data provided"
}

# @data_provider provider_aliases_and_tags
function test_aliases_and_tags_in_the_data_are_resolved() {
  validator::assert_validation_errors "${1}" \
    '{allow_extra_keys: true, properties: {from: {properties: {network: {constraints: [not_null]}}}}}' \
    "from.network: Value should not be null"
}

function provider_aliases_and_tags() {
  bashunit::data_set $'base: &b {network: null}\nfrom: *b'
  bashunit::data_set $'base: &b {network: null}\nfrom: {<<: *b}'
  bashunit::data_set 'from: !custom {network: null}'
}

# @data_provider provider_merges
function test_a_key_wins_over_a_merged_one() {
  validator::assert_validation_errors "$@"
}

function provider_merges() {
  local schema='{allow_extra_keys: true, properties: {a: {properties: {b: {constraints: [{enum: [own]}]}}}}}'
  bashunit::data_set $'x: &x {b: merged}\na: {<<: *x, b: own}' "${schema}"
  bashunit::data_set $'x: &x {b: merged}\na: {b: own, <<: *x}' "${schema}"
  # The first merge of a list wins.
  bashunit::data_set $'x: &x {b: own}\ny: &y {b: merged}\na: {<<: [*x, *y]}' "${schema}"

  bashunit::data_set 'a: own' $'x-a: &a {constraints: [{enum: [merged]}]}\nproperties: {a: {<<: *a, constraints: [{enum: [own]}]}}'
  bashunit::data_set 'a: own' $'x-a: &a {constraints: [{enum: [merged]}]}\nproperties: {a: {constraints: [{enum: [own]}], <<: *a}}'
}

function test_root_keys_from_a_merge_are_validated() {
  validator::assert_validation_errors $'base: &b {name: null}\n<<: *b' \
    'constraints: [{validate: has("name"), message: name is required}]
allow_extra_keys: true
properties: {name: {constraints: [not_null]}}' "name: Value should not be null"
}

function test_data_may_be_larger_than_an_environment_variable() {
  local padding
  padding="$(printf '%0200000d' 0)"

  validator::assert_errors_contains \
    "$(validator::validate_node $'name: null\npadding: "'"${padding}"'"' 'properties: {name: {constraints: [not_null]}}')" \
    "name" "Value should not be null"
}

function test_a_schema_may_be_larger_than_an_argument() {
  local long
  long="$(printf '%0200000d' 0)"

  local errors
  errors="$(validator::validate_node 'x: 1' 'constraints:
  - {validate: "false", message: "'"${long}"'"}
  - {validate: "false", message: last}')"

  assert_same $'200000\n4' "$(yq '.[].message | length' <<< "${errors}")"
}

# Validates with a yq that records its calls, and prints how many there were.
function count_yq_calls() {
  local dir="${TMP}/countbin" calls="${TMP}/yq_calls"
  mkdir -p "${dir}"
  printf '#!/bin/sh\necho call >> "%s"\nexec "%s" "$@"\n' "${calls}" "$(type -P yq)" > "${dir}/yq"
  chmod +x "${dir}/yq"
  : > "${calls}"

  (PATH="${dir}:${PATH}"; validator::validate_node "$@" > /dev/null)
  grep -c call "${calls}"
}

# @data_provider provider_sizes
function test_the_number_of_yq_calls_is_constant() {
  assert_equals 2 "$(count_yq_calls "$@")"
}

function provider_sizes() {
  bashunit::data_set 'x' 'constraints: [not_null]'

  local schema='constraints: [not_null, {validate: has("a"), message: m}]
properties:
  a: {constraints: [not_null, not_null], properties: {b: {constraints: [not_null]}}}
  c: {constraints: [not_null, not_null]}
  d: {constraints: [not_null]}'
  bashunit::data_set '{a: {b: 1}, c: 2, d: 3}' "${schema}"
  bashunit::data_set '{a: {b: null}, c: null, d: null}' "${schema}"

  schema='items: {constraints: [not_null], properties: {a: {required: true}}}'
  bashunit::data_set '[{a: 1}]' "${schema}"
  bashunit::data_set '[{a: 1}, {a: 2}, {}, null, {a: 3}]' "${schema}"
}

# --- validator::eval_constraint ---

function test_eval_constraint_reports_the_given_path() {
  local error
  error="$(validator::eval_constraint not_null 'null' a.b)"
  assert_equals "a.b" "$(yq '.path' <<< "${error}")"

  error="$(validator::eval_constraint not_null 'null')"
  assert_equals "." "$(yq '.path' <<< "${error}")"
}

function test_eval_constraint_ignores_a_path_in_the_callers_scope() {
  call_without_path() {
    # shellcheck disable=SC2034 # the callee must not read it
    local path=wrong
    validator::eval_constraint not_null 'null'
  }

  local error
  error="$(call_without_path)"

  assert_equals "." "$(yq '.path' <<< "${error}")"
}

function test_eval_constraint_takes_arguments() {
  assert_same "Should be one of: 'a'" "$(validator::eval_constraint 'enum: [a]' 'b' | yq '.message')"
  assert_same "" "$(validator::eval_constraint 'enum: [a]' 'a')"
}

# --- Loading ---

function test_builtin_constraints_come_from_the_resources_file() {
  local copy="${TMP}/copied-validator"
  cp -r "${BASH_SOURCE[0]%/*}/.." "${copy}"
  cat > "${copy}/resources/constraints.yaml" <<'EOF'
not_null:
  validate: . != null
  message: "Copied message"
EOF

  local output
  output="$(bash -c '. "$1"; require "$2/index.sh"; validator::eval_constraint not_null null' _ "${TEST_BOOTSTRAP}" "${copy}" 2>&1)"

  assert_contains "Copied message" "${output}"
}

function test_a_missing_constraints_file_fails_loudly() {
  local copy="${TMP}/partial-validator"
  cp -r "${BASH_SOURCE[0]%/*}/.." "${copy}"
  rm "${copy}/resources/constraints.yaml"

  local output code=0
  output="$(bash -c '. "$1"; require "$2/index.sh"; set +e; validator::eval_constraint not_null x' _ "${TEST_BOOTSTRAP}" "${copy}" 2>&1)" || code=$?

  assert_equals 1 "${code}"
  assert_contains "No such file or directory" "${output}"
  assert_not_contains "unknown constraint" "${output}"
}

# @data_provider provider_unsupported_yq
function test_loading_fails_with_the_yq_of_::1::() {
  local dir="${TMP}/fakebin"
  mkdir -p "${dir}"
  printf '#!/bin/sh\n%s\n' "${1}" > "${dir}/yq"
  chmod +x "${dir}/yq"

  local code=0 output
  # shellcheck disable=SC2016 # expanded by the child shell, not this one
  output="$(PATH="${dir}" "${BASH}" -c '
    . "$1"
    set +e # the bootstrap sets -e, which would end the shell before require reports
    require validator
    echo "still running"' _ "${TEST_BOOTSTRAP}" 2>&1)" || code=$?

  assert_equals 1 "${code}"
  assert_contains "validator: error: validator needs mikefarah's yq v4.47.1 or later${2}" "${output}"
  assert_contains "failed to load" "${output}"
  assert_not_contains "still running" "${output}"
}

function provider_unsupported_yq() {
  # The Python yq.
  bashunit::data_set 'echo "yq 3.4.3"' " (https://github.com/mikefarah/yq)"
  bashunit::data_set 'echo "yq (https://github.com/mikefarah/yq/) version v4.47.0"' ", not v4.47.0"
  bashunit::data_set 'echo "yq (https://github.com/mikefarah/yq/) version v3.4.1"' ", not v3.4.1"
  bashunit::data_set 'echo "yq (https://github.com/mikefarah/yq/) version v4.047.1"' " (https://github.com/mikefarah/yq)"
  bashunit::data_set 'exit 1' " (https://github.com/mikefarah/yq)"
}

function provider_supported_yq() {
  bashunit::data_set 'echo "yq (https://github.com/mikefarah/yq/) version v4.47.1"'
  bashunit::data_set 'echo "yq (https://github.com/mikefarah/yq/) version v4.100.0"'
  bashunit::data_set 'echo "yq (https://github.com/mikefarah/yq/) version v5.0.0"'
}

# @data_provider provider_supported_yq
function test_loading_accepts_the_yq_of_::1::() {
  local dir="${TMP}/fakebin"
  mkdir -p "${dir}"
  printf '#!/bin/sh\n%s\n' "${1}" > "${dir}/yq"
  chmod +x "${dir}/yq"

  local code=0 output
  # shellcheck disable=SC2016 # expanded by the child shell, not this one
  output="$(PATH="${dir}" "${BASH}" -c '
    . "$1"
    require validator
    echo "loaded"' _ "${TEST_BOOTSTRAP}" 2>&1)" || code=$?

  assert_equals 0 "${code}"
  assert_equals "loaded" "${output}"
}

# 0.0.0 is older than any version the package may need, before its release or
# after bin/release bumps it.
function test_loading_fails_with_an_older_core() {
  local code=0 output
  # shellcheck disable=SC2016 # expanded by the child shell, not this one
  output="$("${BASH}" -c '
    . "$1"
    __CAIRN_VERSION=0.0.0
    require validator
    echo "still running"' _ "${TEST_BOOTSTRAP}" 2>&1)" || code=$?

  assert_equals 1 "${code}"
  assert_contains "cairn: error: cairn 0.0.0 is too old:" "${output}"
  assert_not_contains "still running" "${output}"
}
