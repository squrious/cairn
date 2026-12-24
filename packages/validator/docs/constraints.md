# Constraints

Everything that can go in the `constraints` list of a schema node. The schema
itself is described in the [README](../README.md#schema).

- [Writing a constraint](#writing-a-constraint)
- [Built-in constraints](#built-in-constraints)
  - [`not_null`](#not_null)
  - [`type`](#type)
  - [`enum`](#enum)
  - [`min_length` and `max_length`](#min_length-and-max_length)
  - [`min` and `max`](#min-and-max)
  - [`pattern`](#pattern)
  - [`exactly_one_of`](#exactly_one_of)
- [Inline constraints](#inline-constraints)
- [Your own messages](#your-own-messages)
- [Missing keys and null values](#missing-keys-and-null-values)

## Writing a constraint

A constraint is one of:

- the name of a built-in: `not_null`;
- the name of a built-in with its argument, a value or a list:
  `min_length: 1`, `enum: [tcp, udp]`;
- an [inline constraint](#inline-constraints), with your own expression.

```yaml
properties:
  protocol:
    constraints:
      - not_null
      - enum: [tcp, udp]
      - validate: . != "udp"
        message: "udp is not supported yet"
```

Each item of the list holds one constraint, and a `message`, which built-ins can
do without. They all run, in the order of the list: a value can break several of
them.

The argument of a built-in is checked when the schema is read, even where the
data has nothing to check: `min_length: x` is an error of the call,
`Constraint 'min_length' needs an integer, 0 or more.`

## Built-in constraints

They are defined in `resources/constraints.yaml`. Each one checks the values it
applies to and lets the others pass: `min_length` ignores a number, `pattern` a
list. [`type`](#type) is the check for those, and only [`not_null`](#not_null)
refuses null.

### `not_null`

The value isn't null.

```yaml
properties:
  name:
    constraints: [not_null]
```

- `name: web` and `name: ""` pass.
- `name: null` and `name:` fail: `name: Value should not be null`.
- `{}` passes: a missing key is the business of
  [`required`](../README.md#schema), a key of the schema node.

### `type`

The value is of the type given, or of one of the types of a list: `string`,
`integer`, `number` (an integer or not), `boolean`, `map` or `list`.

```yaml
properties:
  port:
    constraints:
      - type: integer
  tag:
    constraints:
      - type: [string, integer]
```

- `port: 80` passes.
- `port: "80"` fails: `port: Should be of type: 'integer'`.
- `tag: [a]` fails: `tag: Should be of type: 'string', 'integer'`.
- `port: null` passes: add [`not_null`](#not_null) to refuse it.

YAML 1.2 decides the type: `yes` and `2024-01-01` are strings, `.inf`, `-.inf`
and `.nan` are numbers. The data goes through JSON first, where `1.0` and `1e3`
are integers.

Its message is `Should be of type: {args}`. In it, and in
[your own](#your-own-messages):

- `{args}`: the types, each in single quotes, separated by `, `:
  `'string', 'integer'`.

### `enum`

The value is one of the arguments, a list. The type counts: `1` isn't `"1"`.

```yaml
properties:
  protocol:
    constraints:
      - enum: [tcp, udp]
```

- `protocol: tcp` passes.
- `protocol: icmp` fails: `protocol: Should be one of: 'tcp', 'udp'`.
- `protocol: null` passes: add [`not_null`](#not_null) to refuse it.

Its message is `Should be one of: {args}`. In it, and in
[your own](#your-own-messages):

- `{args}`: the arguments, separated by `, `, strings in single quotes:
  `'tcp', 'udp'`, or `80, 443`.

### `min_length` and `max_length`

The length of the value is at least, or at most, the argument, an integer: the
characters of a string, the items of a list, the keys of a map.

```yaml
properties:
  name:
    constraints:
      - min_length: 1
      - max_length: 63
```

- `name: web` passes, and so does `name: 日本`: two characters, not six bytes.
- `name: ""` fails: `name: Length should be at least 1`.
- `name: 42` and `name: null` pass: add [`type`](#type) or
  [`not_null`](#not_null) to refuse them.

Their messages are `Length should be at least {args}` and
`Length should be at most {args}`. In them, and in
[your own](#your-own-messages):

- `{args}`: the argument: `1`.

### `min` and `max`

The value is at least, or at most, the argument, a number.

```yaml
properties:
  port:
    constraints:
      - type: integer
      - min: 1
      - max: 65535
```

- `port: 80` passes.
- `port: 0` fails: `port: Should be at least 1`.
- `port: "70000"` passes `min` and `max`: `type: integer` refuses it.
- `port: null` passes all three: add [`not_null`](#not_null) to refuse it.

`.inf` is at least any number, `-.inf` at most any, and `.nan` is neither: it
fails both.

Their messages are `Should be at least {args}` and `Should be at most {args}`.
In them, and in [your own](#your-own-messages):

- `{args}`: the argument: `1`.

### `pattern`

The value matches the argument, a regular expression in
[Go's syntax](https://github.com/google/re2/wiki/Syntax). It matches anywhere in
the string unless it says otherwise, with `^` and `$`.

```yaml
properties:
  name:
    constraints:
      - pattern: '^[a-z][a-z0-9-]*$'
```

- `name: web-1` passes.
- `name: Web` fails: `name: Should match '^[a-z][a-z0-9-]*$'`.
- `name: 42` and `name: null` pass: add [`type`](#type) or
  [`not_null`](#not_null) to refuse them.

In YAML, single quotes keep backslashes as written: `'^\d+$'`.

Unlike other arguments, an invalid expression shows only when a string reaches
it: the call then fails with
`Failed to evaluate constraint '{"pattern":"["}' at 'name'.`

Its message is `Should match {args}`. In it, and in
[your own](#your-own-messages):

- `{args}`: the expression, in single quotes: `'^[a-z][a-z0-9-]*$'`.

### `exactly_one_of`

The node has exactly one of the keys given as arguments, a list. As for
`required`, a key counts even when its value is null.

```yaml
constraints:
  - exactly_one_of: [from, to]
```

- `from: a` and `from: null` pass.
- `{from: a, to: b}`, `{from: a, to: null}` and `{}` fail: `.: Exactly one is required: 'from', 'to'`.

It fails too when the node is null or isn't a map. The keys are also listed in
the `properties` of the node, unless it has `allow_extra_keys: true`.

Its message is `Exactly one is required: {args}`. In it, and in
[your own](#your-own-messages):

- `{args}`: the keys, separated by `, `, strings in single quotes:
  `'from', 'to'`.

## Inline constraints

A map with two required keys:

- `validate`: a [yq](https://mikefarah.gitbook.io/yq) expression, run on the
  value of the node;
- `message`: the error.

```yaml
properties:
  port:
    constraints:
      - validate: . > 0 and . < 65536
        message: "port must be between 1 and 65535"
```

- `port: 80` passes.
- `port: 70000` fails: `port: port must be between 1 and 65535`.

The constraint fails when the expression gives `false`, and only then: null, no
result or several results pass. An expression that yq can't run is an error of
the call, not of the data.

`.inf`, `-.inf` and `.nan` compare as numbers: `.inf > 0` is true, and `.nan`
is neither more nor less than anything. In an expression, they read as Go writes
them, whatever their YAML spelling: `tostring` gives `inf`, `-inf` or `nan`.

Each expression runs on its own copy of the data, so it can't change what the
next one sees.

In yq, `and` and `or` bind looser than `|`: `.a | . > 0 and . < 10` reads as
`(.a | . > 0) and (. < 10)`, where the second `.` is the node, not `.a`. Wrap a
piped operand in parentheses: `.a | (. > 0 and . < 10)`.

## Your own messages

A `message` next to the name of a built-in replaces the default one. Each
built-in lists the variables its message takes; `{args}`, the argument, is the
only one, and every `{args}` is replaced:

```yaml
properties:
  protocol:
    constraints:
      - not_null:
        message: "say which protocol to use"
      - enum: [tcp, udp]
        message: "unsupported protocol, use {args}"
```

- `protocol: null` fails: `protocol: say which protocol to use`.
- `protocol: icmp` fails: `protocol: unsupported protocol, use 'tcp', 'udp'`.

A built-in without arguments then takes a colon, with nothing after it. Its
message has no variable, and neither has the message of an inline constraint:
an `{args}` there stays as written.

The errors about the shape of the data have no message of their own to replace:
`Key is required`, `Unknown key` and `Should be a map`.

## Missing keys and null values

A key missing from the data is not validated: its constraints don't run. Null is
a value like another, but only [`not_null`](#not_null) refuses it among the
built-ins that look at the value. So they add up with `required` without getting
in each other's way:

```yaml
properties:
  a:                      # a missing key, null, tcp or udp
    constraints: [enum: [tcp, udp]]
  b:                      # a missing key, tcp or udp
    constraints: [not_null, enum: [tcp, udp]]
  c:                      # null, tcp or udp
    required: true
    constraints: [enum: [tcp, udp]]
  d:                      # tcp or udp
    required: true
    constraints: [not_null, enum: [tcp, udp]]
```
