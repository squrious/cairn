# Cairn

Organize Bash code in files and packages, loaded with one function:
`require`.

The core, `core/cairn.sh`, is one pure-Bash file you copy into your project.
While the version is 0.x, the API may change between minor versions.

## Requirements

Bash 4.4 or later (on macOS, install it with Homebrew: the system
`/bin/bash` is 3.2).

## Install

Copy the latest release of the core into your project:

```bash
mkdir -p lib
curl -fsSL https://github.com/squrious/cairn/releases/latest/download/cairn.sh -o lib/cairn.sh
```

Commit it, and source it from your script: the [Quickstart](#quickstart) shows
how. To update, read [CHANGELOG.md](CHANGELOG.md) and run the same command
again. For a given version, replace `latest/download` with `download/v0.1.0`.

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

The full example is in [examples/1-module](examples/1-module). The examples
hold only your files: to run one from a clone of this repo, copy the core into
it first.

```bash
mkdir -p examples/1-module/lib && cp core/cairn.sh examples/1-module/lib/
examples/1-module/hello.sh
```

## Commands

`cairn::assert_bin <command>` exits when a command is missing, so a module
can state what it needs at its top:

```bash
# src/greet.sh
cairn::assert_bin yq && {
    [[ "$(yq --version 2>&1)" == *mikefarah* ]] || {
        log::error "greet needs mikefarah's yq v4"
        return 1
    }
}
```

```console
$ ./hello.sh                  # yq not installed
cairn: error: missing required command: yq
```

The block after `&&` checks what the command's presence doesn't tell, here
its flavor. `return 1` fails the `require` that loads the file, and the script
stops.

## Logging (optional)

Nothing above needs `log`, but the core has leveled logs on stderr, one
channel per file:

<!-- file: examples/3-logging/hello.sh -->
```bash
#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"

log::channel hello
require ./src/greet

if [[ "${1:-}" == "-v" ]]; then
    log::set_level debug
    shift
fi

greet::hello "${1:-world}"
log::info "done"
```

<!-- file: examples/3-logging/src/greet.sh -->
```bash
#!/usr/bin/env bash

log::channel greet

greet::hello() {
    log::debug "greeting ${1:?name}"
    printf 'Hello, %s!\n' "${1}"
}
```

`log::channel <name>` names the channel of the file that calls it. It is
optional: a file without it logs on the channel of its caller. The default
level is `info`; `log::set_level` changes it. `log::set_channels "-greet"`
mutes a channel (errors always show).

```console
$ ./hello.sh
Hello, world!
hello: info: done
$ ./hello.sh -v Cairn
greet: debug: greeting Cairn
Hello, Cairn!
hello: info: done
```

The full example is in [examples/3-logging](examples/3-logging).

The package [`fancy-logger`](packages/fancy-logger) prints
`[channel] [LEVEL] message` lines, colored in a terminal. It replaces
`log::format`, so loading it is all it takes. Packages are copied into `lib/`,
which the script registers with `cairn::path::register`:

<!-- file: examples/4-fancy-logger/hello.sh -->
```bash
#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"
cairn::path::register ./lib
require fancy-logger

log::channel hello
require ./src/greet

log::set_level debug
log::set_channels "-greet"

greet::hello "${1:-world}"
log::info "done"
```

`greet.sh` is the one of the previous example. `log::set_channels "-greet"` is
the core's, as before. Every line reads `[channel] [LEVEL] message`; in a
terminal it is colored, and anywhere else (a pipe, a log file) it is the same
text without colors:

```console
$ ./hello.sh                # in a terminal, colored
Hello, world!
[hello] [INFO] done
$ ./hello.sh 2>&1 | cat     # not a terminal
Hello, world!
[hello] [INFO] done
```

The full example is in [examples/4-fancy-logger](examples/4-fancy-logger); to
run it from a clone, copy `packages/fancy-logger` into its `lib/` next to
`cairn.sh`.

## Official packages

- [`fancy-logger`](packages/fancy-logger): bracketed log lines, colored in a
  terminal. Install it from the same release as `cairn.sh`:

  ```bash
  curl -fsSL https://github.com/squrious/cairn/releases/latest/download/fancy-logger.sh -o lib/fancy-logger.sh
  ```

## Documentation

- [API reference](docs/api.md): every function of the core.
- [Packages](docs/packages.md): installing packages, loading one file of a
  package, and writing your own.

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
