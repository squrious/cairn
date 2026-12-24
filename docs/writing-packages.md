# Writing a package

This page goes from a folder in your project to a published package. To install
one, see [Using packages](using-packages.md).

## Start in your project

A package is a folder with an `index.sh`, its entry. Its other scripts go in its
own `src/`:

```
hello/
  hello.sh
  lib/cairn.sh
  src/
    greet/
      index.sh
      src/format.sh
```

The script registers the folder that holds its packages, then loads them by name:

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

[examples/2-own-package](../examples/2-own-package) has every file. A package can
also be a single file: `src/greet.sh` loads with `require greet` too.

## Names

- A package name is lowercase letters, digits and `-`. `log`, `require` and
  `cairn` belong to the core.
- Functions are `<namespace>::<function>`, lowercase. The namespace is the
  package name with `-` replaced by `_`: `fancy-logger` defines
  `fancy_logger::colors`.
- Private functions start with `__`: `__greet::format`.
- Globals the package keeps for itself are `__<NAMESPACE>_*`, declared with
  `declare -g`: `require` sources a file from inside a function, where a plain
  `declare` would be local.

## Say what it needs

The top of `index.sh` names the log channel, then what the package needs, one
per line: the core's version, the packages whose functions it calls, and the
commands it runs.

```bash
#!/usr/bin/env bash

log::channel greet

cairn::assert_version 0.2.0
require strings
cairn::assert_bin yq && {
    [[ "$(yq --version 2>&1)" == *mikefarah* ]] || {
        log::error "greet needs mikefarah's yq v4"
        return 1
    }
}
```

Each one stops the script with an error when something is missing:

```console
$ ./hello.sh                  # the core is too old
cairn: error: cairn 0.1.0 is too old: 0.2.0 or later is needed
$ ./hello.sh                  # yq is not installed
cairn: error: missing required command: yq
```

`cairn::assert_version` takes the first version of the core that has what the
package uses. The block after `cairn::assert_bin yq` checks what the command's
presence doesn't tell, here its flavor.

The shebang tells editors and `shellcheck` that the file is Bash. `index.sh` is
never run, so it isn't executable.

## Only define when loading

Loading a package defines functions and globals, `require`s what it needs and
checks it. It doesn't change shell options, call `exit`, set traps, write files or
run anything with an effect: whoever loads it decides when that happens, by
calling its functions.

To fail its load, a file runs `return 1` at its top; `require` then stops the
script. The caller's `set -e` doesn't apply while a file loads. A failing last
command fails the load too, since `.` returns its status: end a file with a
function definition, or make sure its last line succeeds.

## Report failures

A function reports failure with `return 1` and logs why: its caller decides what
the failure means, and only a script decides to `exit`. A missing required
argument is read with `${1:?<name>}` (`${1?<name>}` when an empty string is
valid), which stops the script with the argument's name: it is a bug in the
caller.

## Find its own files

A package finds its data files from its own location, never from the project's
layout. Inside a function, `BASH_SOURCE[0]` is the file that defined it:

```bash
greet::template() {
    cat "${BASH_SOURCE[0]%/*}/resources/greeting.txt"
}
```

## Give it its own repository

```
validator/
  index.sh
  src/
  tests/
  cairn_packages.txt      # what the package needs
  .gitignore              # cairn_packages/ and cairn_packages.lock
```

`cairn_packages.txt` lists the packages that `index.sh` requires, in the
[same format](using-packages.md#install-a-package) as a project's:

```
strings 1.2.0 https://raw.githubusercontent.com/acme/strings/v{version}/strings.sh
```

Installing the package installs them too. In the package's own repository, run
the install to get them for its tests.

**Don't commit the lock file of a package.** Only the lock of the project that
installs it counts, and it covers the package's dependencies: one in the package
would be ignored, and would suggest that it protects its users.

## Test it

A test mocks a command by defining a function of the same name:
`cairn::assert_bin` accepts it, and the package's code calls it instead of the
command.

```bash
function test_greet_reads_the_yq_output() {
    yq() { echo "world"; }
    assert_equals "Hello, WORLD!" "$(greet::from_config)"
}
```

## Share test assertions

Assertions that the tests of other packages can use, such as checks on what
your functions print, go in `bashunit/`, not `tests/`: a test loads them by
name, and `tests/` stays the package's own, free to leave out of an archive.

```bash
# bashunit/assertions.sh
require greet

# greet::assert_greeted <name> <output>
#
# Passes when the output greets the name.
greet::assert_greeted() {
    assert_equals "Hello, ${1}!" "${2}"
}
```

```bash
# tests/deploy_test.sh, in a project that uses greet
require greet/bashunit/assertions
```

Only `bashunit/` and `tests/` may call bashunit.

## Publish it

A package is published at any `https://` URL that contains its version.

- **A single script** can be a file of a Git tag. It can't list dependencies.
- **A folder** is a `.tar.gz` archive that holds one folder, named after the
  package. Git makes one from a tag, without the ignored files:

  ```bash
  git archive --prefix=validator/ -o validator-1.3.0.tar.gz v1.3.0
  ```

  Attach it to a release. The archives that GitHub makes by itself don't work:
  their folder is named after the repository and the tag.

A new version must be compatible with the previous ones of the same major
(`0.<minor>` while it is 0): a project may get it because another package needs
it.

## Try a change in a project

**While you edit**, register the folder that holds the package, before the first
`require`. It wins over the installed version:

```bash
cairn::path::register ../dev    # holds validator/
```

The package's `cairn_packages.txt` is not read there. The dependencies of the
installed version still load; list a new one in the project meanwhile.

**Before a release**, install the package as its users will, from an archive of
your last commit:

```bash
git -C ../dev/validator archive --prefix=validator/ -o /tmp/validator-1.3.0.tar.gz HEAD
```

```
# cairn_packages.txt
validator 1.3.0 file:///tmp/validator-{version}.tar.gz
```

After each new archive, delete the package's line in `cairn_packages.lock` and
install again. Don't commit these changes to the project.
