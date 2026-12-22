# Packages

A package is a folder of Bash code loaded by name: `require greet`. This page
covers using packages, then writing your own. The functions are described in
the [API reference](api.md).

## Using a package

### Install it

Copy the package, a folder or a single file, into a folder of your project such
as `lib/`, and register that folder once, after sourcing the core:

```
hello/
  hello.sh                # entry script(s), at the root or in bin/
  lib/                    # installed: never edited, replaced on update
    cairn.sh
    fancy-logger.sh
  src/                    # yours
```

```bash
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"
cairn::path::register ./lib

require fancy-logger
```

Like `require ./file`, `cairn::path::register ./lib` is relative to the file that
calls it, not to the current directory. A script run through a symlink finds
the symlink's folder: run it by its path, or put its folder on `PATH`.

### How a name is found

`require greet` looks in each registered folder, the last one registered first,
for `greet.sh` or `greet/index.sh`, and loads the first one found. Both in one
folder is an error. So a single file is a package too: `lib/strings.sh` loads
with `require strings`.

A package name is lowercase letters, digits and `-`. `log`, `require` and
`cairn` belong to the core.

### Load one file of a package

A name with a `/` loads that one file of the package, without its
`index.sh`. A package can ship helpers that are not part of its main API,
such as assertions for the tests of code that uses it:

```bash
# tests/deploy_test.sh, in your project
require greet/tests/assertions    # lib/greet/tests/assertions.sh

function test_deploy_greets() {
    greet::assert_greeted "world" "$(deploy::run)"
}
```

Only that file loads: if it calls the package's functions, it requires the
package itself (`require greet` at its top). A name never leaves its package:
`require greet/../other` is an error.

## Writing a package

A package earns its folder when it has more than one file: `index.sh` is the
entry, and other scripts sit in its own `src/`.

```
hello/
  hello.sh
  lib/cairn.sh
  src/
    greet/
      index.sh
      src/format.sh
```

<!-- file: examples/2-own-package/hello.sh -->
```bash
#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"
cairn::path::register ./src

require greet

greet::hello "${1:-world}"
```

<!-- file: examples/2-own-package/src/greet/index.sh -->
```bash
#!/usr/bin/env bash

require ./src/format

greet::hello() {
    __greet::format "${1:?name}"
}
```

<!-- file: examples/2-own-package/src/greet/src/format.sh -->
```bash
#!/usr/bin/env bash

# Private to the package: the `__` prefix says so.
__greet::format() {
    printf 'Hello, %s!\n' "${1^^}"
}
```

```console
$ ./hello.sh
Hello, WORLD!
```

The full example is in
[examples/2-own-package](../examples/2-own-package).

### Names

- Functions are `<namespace>::<function>`, lowercase. The namespace is the
  package name with `-` replaced by `_`: `fancy-logger` defines
  `fancy_logger::colors`.
- Private functions start with `__`: `__greet::format`.
- Globals the package keeps for itself are `__<NAMESPACE>_*`, declared with
  `declare -g`: `require` sources a file from inside a function, where a plain
  `declare` would be local.

### The top of `index.sh`

A module names its log channel, then what it needs: the packages whose
functions it calls and the commands it runs, one per line. The shebang tells
editors and `shellcheck` that the file is Bash; a module is never run, so it
isn't executable.

```bash
#!/usr/bin/env bash

log::channel greet

require strings
cairn::assert_bin yq && {
    [[ "$(yq --version 2>&1)" == *mikefarah* ]] || {
        log::error "greet needs mikefarah's yq v4"
        return 1
    }
}
```

### Loading only defines

Loading a package defines functions and globals, `require`s what it needs and
checks it. It doesn't change shell options, call `exit`, set traps, write
files or run anything with an effect: whoever loads it decides when that
happens, by calling its functions.

To fail its load, a file runs `return 1` at its top; `require` then stops the
script. The caller's `set -e` doesn't apply while a file loads. A failing last
command fails the load too, since `.` returns its status: end a file with a
function definition, or make sure its last line succeeds.

### Report failures

A function reports failure with `return 1` and logs why: its caller decides
what the failure means, and only a script decides to `exit`. A missing
required argument is read with `${1:?<name>}` (`${1?<name>}` when an empty
string is valid), which stops the script with the argument's name: it is a
bug in the caller.

### Its own files

A package finds its data files from its own location, never from the
project's layout. Inside a function, `BASH_SOURCE[0]` is the file that defined
it:

```bash
greet::template() {
    cat "${BASH_SOURCE[0]%/*}/resources/greeting.txt"
}
```

### Tests

A test mocks a command by defining a function of the same name:
`cairn::assert_bin` accepts it, and the package's code calls it instead of
the command.

```bash
function test_greet_reads_the_yq_output() {
    yq() { echo "world"; }
    assert_equals "Hello, WORLD!" "$(greet::from_config)"
}
```
