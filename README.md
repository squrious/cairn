# Cairn

Organize Bash code in files and packages, loaded with one function:
`require`.

The core, `core/cairn.sh`, is one pure-Bash file you copy into your project.
While the version is 0.x, the API may change between minor versions.

## Requirements

Bash 4.4 or later (on macOS, install it with Homebrew: the system
`/bin/bash` is 3.2). Installing external packages also needs `curl`, `tar` and
`sha256sum` or `shasum`.

## Install

Copy the latest release of the core into your project:

```bash
mkdir -p lib
curl -fsSL https://github.com/squrious/cairn.sh/releases/latest/download/cairn.sh -o lib/cairn.sh
```

Commit it, and source it from your script: the [Quickstart](#quickstart) shows
how. To update, read [CHANGELOG.md](CHANGELOG.md) and run the same command
again. For a given version, replace `latest/download` with `download/v0.1.0`.

### With mise

[mise](https://mise.jdx.dev/) can install the core instead, outside your project:

```toml
# mise.toml
[tools]
"github:squrious/cairn.sh" = { version = "latest", asset_pattern = "cairn.sh", bin = "cairn.sh" }
```

A script then sources it with:

```bash
. "$(mise -C "$(dirname "${BASH_SOURCE[0]}")" which cairn.sh)"
```

`-C` makes mise read the `mise.toml` of the script's project. Without it, mise
uses the current directory, and the script fails when run from elsewhere. Pin a
version to run the same core everywhere.

## Why not plain source

Sourcing files with `.` works until the project grows:

- `.` resolves a relative path against the current directory, so a script
  breaks under cron or when run from another folder;
- every file repeats `"$(dirname "${BASH_SOURCE[0]}")"`, and `$0` is wrong in
  a sourced file;
- a file gets sourced twice when two files need it;
- a failed load goes unnoticed without `set -e`;
- a sourced file can change the caller's shell options, and it sees the
  caller's positional parameters.

`require` resolves against the calling file, loads each file once, stops the
script when a load fails whatever `set -e`, and restores the caller's shell
options and `$@`.

## Quickstart

The smallest project is a script, the core and one module of yours:

```
hello/
  hello.sh
  lib/cairn.sh
  src/greet.sh
```

<!-- file: examples/1-module/hello.sh -->
```bash
#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"

require ./src/greet

greet::hello "${1:-world}"
```

<!-- file: examples/1-module/src/greet.sh -->
```bash
#!/usr/bin/env bash

greet::hello() {
    printf 'Hello, %s!\n' "${1:?name}"
}
```

`require ./src/greet` loads a file relative to the file that asks, the `.sh`
being optional, and only once. Run it from anywhere:

```console
$ ./hello.sh
Hello, world!
$ cd /tmp && ~/hello/hello.sh Cairn
Hello, Cairn!
```

## External packages

A project lists the packages it needs in a file named `cairn_packages.txt`, with
their version and URL, and installs them:

<!-- file: examples/4-fancy-logger/cairn_packages.txt -->
```
# Log lines, colored in a terminal
fancy-logger 0.1.0 https://github.com/squrious/cairn.sh/releases/download/v{version}/fancy-logger.sh
```

```bash
bash lib/cairn.sh install       # or, with mise: mise exec -- cairn.sh install
```

Scripts then load it with `require fancy-logger`.
[Using packages](docs/using-packages.md) has the details, and
[Writing a package](docs/writing-packages.md) explains how to make yours.

The official packages:

- [`fancy-logger`](packages/fancy-logger): bracketed log lines, colored in a
  terminal.
- [`validator`](packages/validator): checks a YAML document against a schema.

## Logging (optional)

The core also has leveled logs on stderr, with one channel per file:

```bash
log::channel hello
log::info "done"
```

```console
$ ./hello.sh
hello: info: done
```

The [API reference](docs/api.md#logging) describes the levels and how to mute a
channel.

## Examples

Each one is a small project, with a README that says how to run it:

- [1-module](examples/1-module): the script above.
- [2-own-package](examples/2-own-package): a package of your project, loaded by
  its name.
- [3-logging](examples/3-logging): levels and channels.
- [4-fancy-logger](examples/4-fancy-logger): an external package, installed.

## Documentation

- [Using packages](docs/using-packages.md): installing, upgrading and loading
  them.
- [Writing a package](docs/writing-packages.md): from a folder in your project to
  a published package.
- [API reference](docs/api.md): every function of the core.

## Development

Run `mise trust && mise install` once to get the pinned tools, then:

```bash
bin/test    # the test suites
bin/lint    # shellcheck
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the rules and
[CHANGELOG.md](CHANGELOG.md) for what changed.

## License

MIT: see [LICENSE](LICENSE).
