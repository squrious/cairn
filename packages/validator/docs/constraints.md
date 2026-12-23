# Constraints

Everything that can go in the `constraints` list of a schema node. The schema
itself is described in the [README](../README.md#schema).

- [Writing a constraint](#writing-a-constraint)
- [Built-in constraints](#built-in-constraints)
  - [`not_null`](#not_null)
  - [`enum`](#enum)
  - [`exactly_one_of`](#exactly_one_of)
- [Inline constraints](#inline-constraints)
- [Your own messages](#your-own-messages)
- [Missing keys and null values](#missing-keys-and-null-values)

## Writing a constraint

A constraint is one of:

- the name of a built-in: `not_null`;
- the name of a built-in with its arguments, a list: `enum: [tcp, udp]`;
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

## Built-in constraints

They are defined in `resources/constraints.yaml`.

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

### `enum`

The value is one of the arguments. The type counts: `1` isn't `"1"`.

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

- `{args}`: the arguments, each in single quotes, separated by `, `:
  `'tcp', 'udp'`.

### `exactly_one_of`

The node has exactly one of the keys given as arguments. As for `required`, a
key counts even when its value is null.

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

- `{args}`: the keys, each in single quotes, separated by `, `: `'from', 'to'`.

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

yq can't compare `.inf`, `-.inf` or `.nan` with a number: `. > 0` on one of them
is such an error. To refuse them instead, check the value first:

```yaml
properties:
  port:
    constraints:
      - validate: (tostring | test("(?i)^[-+]?\.(inf|nan)$") | not) and . > 0
        message: "port must be positive"
```

Each expression runs on its own copy of the data, so it can't change what the
next one sees.

## Your own messages

A `message` next to the name of a built-in replaces the default one. Each
built-in lists the variables its message takes; `{args}`, the arguments, is the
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
