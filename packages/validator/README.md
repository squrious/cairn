# validator

Experimental: the API will change before 1.0.

Validates a YAML document against a schema and lists the errors. Needs
[mikefarah's yq](https://github.com/mikefarah/yq) v4.47.1 or later and Cairn
0.3.0 or later: loading the package fails with another yq or an older core.

## Installing

Declare it in your project's `cairn_packages.txt`, then run
`bash lib/cairn.sh install`:

```
validator 0.3.0 https://github.com/squrious/cairn.sh/releases/download/v{version}/validator.tar.gz
```

Take the version of your `cairn.sh`. Scripts then load it with
`require validator`, and tests its [assertions](docs/api.md#test-assertions)
with `require validator/bashunit/assertions`.

## Validating

```bash
require validator

schema='
properties:
  name:
    required: true
    constraints: [not_null]
  protocol:
    constraints:
      - enum: [tcp, udp]
  port:
    constraints:
      - validate: . > 0 and . < 65536
        message: "port must be between 1 and 65535"
'

errors="$(validator::validate_node '{port: 70000, protcol: tcp}' "${schema}")"
validator::is_valid "${errors}" || echo "${errors}"
# - path: protcol
#   message: 'Unknown key, should be one of: ''name'', ''protocol'', ''port'''
# - path: name
#   message: Key is required
# - path: port
#   message: port must be between 1 and 65535
```

## Schema

A node of the schema describes a value of the data. All its keys are optional:

- `properties`: a map of child schemas, one per key the data may have. The value
  must then be a map, or null.
- `items`: the schema of every element of a list. The value must then be a list,
  or null. It can't go with `properties`.
- `required`: whether the key must exist, `true` or `false` (the default). Only
  for a property. Its value may still be null: the `not_null` constraint refuses
  that.
- `allow_extra_keys`: whether the data may have keys that `properties` doesn't
  list. The default is `false`, or `true` for a node without `properties`. It
  holds for its node only, not for the children.
- `constraints`: a list of checks on the value: a built-in (`not_null`,
  `type: integer`, `enum: [tcp, udp]`…) or your own yq expression with its
  message. They are all in [docs/constraints.md](docs/constraints.md).
- `x-…`: anything you like. The validator ignores it, which leaves a place for
  the nodes you reuse with a YAML alias.

```yaml
x-port: &port
  constraints:
    - validate: . > 0 and . < 65536
      message: "port must be between 1 and 65535"

properties:
  http: *port
  https: *port
```

A list of maps:

```yaml
items:
  properties:
    name: {required: true}
    ports:
      items:
        constraints: [not_null]
```

What is missing from the data is not validated: neither the constraints of an
optional key nor its children, `required` ones included. A null map skips its
children too, and an empty list is valid.

A mistake in the schema is an error, not a passing check, even under a key
missing from the data: an unknown key (`requird`) or built-in
(`unknown constraint 'not_nul'`), a value of the wrong kind (`name: not_null`),
missing or useless arguments, an inline constraint without `validate` or
`message`, `required` anywhere but on a property. In the log, `*` stands for the
elements of a list: `The schema of 'ports.*' has an unknown key: 'requird'`.

YAML aliases and merge keys (`<<`) are resolved, in the schema and in the data. An
explicit key wins over a merged one, whatever their order.
Only the first document of the data is checked.

The package reads its built-ins from `resources/constraints.yaml` on each call,
next to its `index.sh`.

### Merging schemas

A schema split over several files is merged with yq before the call. `*+`
appends the lists, so a node keeps the constraints of every file:

```bash
schema="$(yq eval-all '. as $item ireduce ({}; . *+ $item)' base.yaml extra.yaml)"
errors="$(validator::validate_node "${data}" "${schema}")"
```

## Cost

`validator::validate_node` starts two yq processes, whatever the size of the
schema and the data. Only a failing expression takes more, to find which one.

## Documentation

- [API reference](docs/api.md): every function of the package, and its bashunit
  assertions for the tests of packages that use it.
- [Constraints](docs/constraints.md): the built-ins, their messages, and writing
  your own.
