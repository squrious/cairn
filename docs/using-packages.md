# Using packages

A package is Bash code that `require` loads by name: a folder with an
`index.sh`, or a single file. To write one, see
[Writing a package](writing-packages.md). The functions are described in the
[API reference](api.md).

## Install a package

List the packages in a file named `cairn_packages.txt`, at the root of the
project:

```
hello/
  hello.sh
  cairn_packages.txt      # yours: commit it
  cairn_packages.lock     # written by the install: commit it
  cairn_packages/         # written by the install: add it to .gitignore
  lib/cairn.sh
```

<!-- file: examples/4-fancy-logger/cairn_packages.txt -->
```
# Log lines, colored in a terminal
fancy-logger 0.1.0 https://github.com/squrious/cairn.sh/releases/download/v{version}/fancy-logger.sh
```

Each line is a name, a version and a URL, separated by spaces. Blank lines and
lines starting with `#` are ignored.

- The version is `MAJOR.MINOR.PATCH`. It means "at least this version, and
  compatible with it".
- The URL is an `https://` or `file://` one ending in `.sh`, for a single script,
  or `.tar.gz`, for an archive.
- `{version}` in the URL stands for the version.

Install after a clone, and each time the list changes:

```bash
bash lib/cairn.sh install
```

Scripts then load the packages by name:

```bash
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"

require fancy-logger
```

`require` never downloads. When the list changed since the last install, even by
a comment, it stops the script and prints the command to run.

- The install looks for `cairn_packages.txt` in the current directory, then in
  the folders above. A script looks from the folder of the file that sources the
  core, so it works from any directory.
- The install deletes anything else it finds in `cairn_packages/`. Don't run two
  installs at once in one project.
- A script can install by itself: it calls `cairn::packages::install` before the
  first `require` of a package.

## Upgrade a package

Change its version in `cairn_packages.txt`, install, and commit the list with
the lock. Installing never upgrades a package by itself.

## The lock file

The first install of a version writes the SHA-256 of its file in
`cairn_packages.lock`. Later ones fail if the URL serves another file, so
everyone gets the file you got. That doesn't mean that this file is safe.

If you trust the new file, delete the line of the package and install again.

The lock covers the dependencies of your packages too.

## Which version is installed

A package can need others, so several lists may name the same one. A script can
only load one version of it, since functions are global:

- the highest version listed is installed;
- two incompatible versions are an error. Compatible means the same major
  version, or the same `0.<minor>` while the major is 0;
- a version in your list lower than a package needs is an error: raise it;
- two URLs for one package are an error. Nobody owns a name, so another URL may
  be another package. URLs are compared before `{version}` is replaced: without
  it, two versions of a package look like two packages.

## How a name is found

`require greet` looks for `greet.sh` or `greet/index.sh`, and loads the first one
found:

1. in the folders the script registered with
   [`cairn::path::register`](api.md#cairnpathregister), the last one first;
2. in `cairn_packages/`.

Both `greet.sh` and `greet/index.sh` in one folder is an error.

## Load one file of a package

A name with a `/` loads that one file, without the package's `index.sh`. A
package can ship helpers this way, such as assertions for your tests:

```bash
# tests/deploy_test.sh, in your project
require greet/bashunit/assertions    # cairn_packages/greet/bashunit/assertions.sh

function test_deploy_greets() {
    greet::assert_greeted "world" "$(deploy::run)"
}
```

A name never leaves its package: `require greet/../other` is an error.
