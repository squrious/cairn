# API reference

The package's public functions, in `index.sh`, and the assertions it offers to
tests, in `bashunit/assertions.sh`. Anything prefixed with `__` is private.

- [Validating](#validating)
  - [`validator::validate_node`](#validatorvalidate_node)
  - [`validator::is_valid`](#validatoris_valid)
  - [`validator::eval_constraint`](#validatoreval_constraint)
- [Test assertions](#test-assertions)
  - [`validator::assert_validation_errors`](#validatorassert_validation_errors)
  - [`validator::assert_errors_contains`](#validatorassert_errors_contains)
  - [`validator::assert_valid_yaml`](#validatorassert_valid_yaml)

## Validating

The functions log the reason of a failure on the `validator` channel. An
expression that fails is named with its path, after yq's own error:

```
Error: 1:1: lexer: invalid input text "foo(.)"
validator: error: Failed to evaluate constraint '{"validate":"foo(.)","message":"m"}' at 'port'.
```

A missing required argument is a bug in the caller: the shell stops, naming the
argument (`…/index.sh: line 37: 2: schema`).

### `validator::validate_node`

```bash
validator::validate_node <data> <schema> [path]
```

Validates `<data>` (YAML; an empty text is null) against a
[schema](../README.md#schema), and prints the errors as a YAML list, `[]` when
the data is valid:

```yaml
- path: ports.1
  message: Value should not be null
```

- `path` is `.` for the root, `a.b` for a child, and `ports.1` for the second
  element of a list. `[path]` prefixes them all, when the data is a part of a
  larger document.
- The errors follow the order of the schema: for a list, all those of a check,
  then all those of the next.

Returns 0 for invalid data too: check the list with
[`validator::is_valid`](#validatoris_valid). Returns 1 when the validation can't
run: invalid YAML, a mistake in the schema, or an expression that fails.

### `validator::is_valid`

```bash
validator::is_valid <errors>
```

Returns 0 when the list printed by
[`validator::validate_node`](#validatorvalidate_node) is empty (`[]`), and 1 for
anything else, an empty text included.

### `validator::eval_constraint`

```bash
validator::eval_constraint <constraint> <data> [path]
```

Checks one [constraint](constraints.md), written as in a schema, and prints its
error (a map with `path` and `message`), or nothing. `[path]` is the path in the
error, `.` by default.

```bash
validator::eval_constraint 'enum: [tcp, udp]' icmp
# path: .
# message: 'Should be one of: ''tcp'', ''udp'''
```

Returns 0 for a broken constraint too, and 1 when it can't be checked, like
[`validator::validate_node`](#validatorvalidate_node).

## Test assertions

[bashunit](https://bashunit.com) assertions, for the tests of packages that use
the validator. A test loads them by name, and the validator with them:

```bash
require validator/bashunit/assertions
```

### `validator::assert_validation_errors`

```bash
validator::assert_validation_errors <data> <schema> [expected]
```

Validates the data and compares all the errors, one `<path>: <message>` line
each, in order. Without `[expected]`, the data must be valid. Also fails when the
validation can't run.

```bash
validator::assert_validation_errors 'port: 22' "${schema}" "port: Should be one of: '80', '443'"
```

### `validator::assert_errors_contains`

```bash
validator::assert_errors_contains <errors> <path> [message]
```

Checks that the list printed by
[`validator::validate_node`](#validatorvalidate_node) has an error at `<path>`,
with that message when given.

### `validator::assert_valid_yaml`

```bash
validator::assert_valid_yaml <yaml>
```

Checks that a text is valid YAML.
