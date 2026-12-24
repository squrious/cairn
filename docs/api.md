# API reference

The core's public functions, in `core/cairn.sh`. Anything prefixed with `__`
is private.

- [Loading code](#loading-code)
  - [`require`](#require)
  - [`cairn::require`](#cairnrequire)
  - [`cairn::path::register`](#cairnpathregister)
  - [`cairn::assert_bin`](#cairnassert_bin)
- [External packages](#external-packages)
  - [`cairn::packages::install`](#cairnpackagesinstall)
  - [`cairn.sh install`](#cairnsh-install)
- [Logging](#logging)
  - [Level functions](#level-functions)
  - [`log::log`](#loglog)
  - [`log::set_level`](#logset_level)
  - [`log::get_level`](#logget_level)
  - [`log::channel`](#logchannel)
  - [`log::set_default_channel`](#logset_default_channel)
  - [`log::get_default_channel`](#logget_default_channel)
  - [`log::set_channels`](#logset_channels)
  - [`log::is_channel_enabled`](#logis_channel_enabled)
  - [`log::format`](#logformat)
- [Version](#version)
  - [`cairn::version`](#cairnversion)
  - [`cairn::assert_version`](#cairnassert_version)
  - [`cairn::semver::is_valid`](#cairnsemveris_valid)
  - [`cairn::semver::is_older`](#cairnsemveris_older)

## Loading code

These functions exit when they fail: after a missing file or command, nothing
is runnable.

A relative path resolves against the file that calls `require`. For an entry
script started through a relative path (`./hello.sh`), the core takes the
working directory at the time it is sourced as the one the script started in:
a script that changes directory must do it after sourcing the core.

### `require`

```bash
require <name or path>
```

Loads a file once.

- A name is looked up in the folders registered with
  [`cairn::path::register`](#cairnpathregister), the last one first:
  `require greet` loads `greet.sh` or `greet/index.sh` from the first folder
  holding one (both in one folder is an error).
  `require greet/bashunit/assertions` loads that one file of the package, and
  nothing else.
- The folder of the [external packages](#external-packages) is searched after
  the folders registered by the script.
- A path starting with `./`, `../` or `/` is relative to the calling file.
- `.sh` is optional.

The file sees no positional parameters, and the caller's `set` options (`-e`,
`-u`, `pipefail`…) are restored after it loads; `shopt` options and `IFS` are
not. It fails to load when it returns non-zero: an explicit `return 1`, or a
failing last command, which `.` returns too.

Exits when the file isn't found or fails to load.

### `cairn::require`

```bash
cairn::require <name or path>
```

The same as [`require`](#require).

### `cairn::path::register`

```bash
cairn::path::register [--append] <folder>
```

Registers a folder names are looked up in. It goes before those already
registered, so the last one registered wins; with `--append`, it goes after
them. A relative path, with or without `./`, is relative to the calling file,
not to the current directory. Registering a folder again does nothing.

Exits when `<folder>` isn't a directory.

### `cairn::assert_bin`

```bash
cairn::assert_bin <command>
```

Checks that a command exists on `PATH`, or as a function (a test's mock
passes). A check of the command's flavor or version can follow:

```bash
cairn::assert_bin yq && {
    [[ "$(yq --version 2>&1)" == *mikefarah* ]] || {
        log::error "needs mikefarah's yq v4"
        return 1
    }
}
```

Exits when the command is missing.

## External packages

The packages a project declares in its `cairn_packages.txt`. How to use them is
in [Using packages](using-packages.md).

The project's file is the nearest `cairn_packages.txt`, going up from the folder
of the file that sources the core, or from the current directory when there is
none (`cairn.sh install`, `bash -c`). Its packages go in the folder
`cairn_packages/` next to it.

### `cairn::packages::install`

```bash
cairn::packages::install
```

Downloads the declared packages, and those they need. It writes the SHA-256 of
each file in `cairn_packages.lock`, and fails when a file no longer matches it.
Does nothing, without network, when neither `cairn_packages.txt` nor the lock has
changed since the last install. `require` finds the packages right after.

It is the only function of the core that needs external commands: `curl`,
`sha256sum` or `shasum`, `tar` for an archive, and the usual file commands.

Returns 1 when it fails. The previous packages stay, unless the failure
happened while replacing them: `require` then asks for a new install.

### `cairn.sh install`

```bash
bash lib/cairn.sh install
```

Runs `cairn::packages::install` from the current directory. Exits with 1 when it
fails, and 2 for other arguments. `--help` prints the usage.

## Logging

Lines go to stderr. The levels, from the most to the least severe, are
`error`, `warning`, `notice`, `info` and `debug`; the default level is `info`.

A line's channel is `LOG_CHANNEL` when set (a function may set a `local
LOG_CHANNEL`), else the channel of the nearest calling file that called
[`log::channel`](#logchannel), else the [default
channel](#logset_default_channel).

The core reads no environment variable for these settings. A script that lets
its users choose through the environment reads its own variable and makes the
call: `log::set_level "${HELLO_LOG_LEVEL:-info}"`.

### Level functions

```bash
log::error <message>…
log::warning <message>…
log::notice <message>…
log::info <message>…
log::debug <message>…
```

Log a line at that level, like [`log::log`](#loglog).

### `log::log`

```bash
log::log <level> <message>…
```

Logs a line when the level and the channel rules show it. The words of the
message are joined with spaces.

Returns 1 for an unknown level.

### `log::set_level`

```bash
log::set_level <level>
```

Sets the lowest level shown.

Returns 1 for an unknown level, which leaves the level as it was.

### `log::get_level`

```bash
log::get_level
```

Prints the level.

### `log::channel`

```bash
log::channel <name>
```

Sets the channel of the calling file: its top-level code and the functions it
defines log on `<name>`. Call it once, at the top of the file. A file without
one logs on the channel of whoever calls it.

Returns 1 for a missing name, a name with whitespace, or a call from outside a
file.

### `log::set_default_channel`

```bash
log::set_default_channel <name>
```

Sets the channel of a line no file names. It is `app` until set. The name is
trimmed.

Returns 1 for a blank name or one with whitespace inside, which leaves the
channel as it was.

### `log::get_default_channel`

```bash
log::get_default_channel
```

Prints the default channel.

### `log::set_channels`

```bash
log::set_channels <rule>…
```

Replaces the channel rules. Rules come as separate arguments or in one string
split on whitespace:

- `-name` hides the lines of a channel;
- `+name`, or `name`, shows them;
- `-*` and `+*` apply to every channel.

The last matching rule wins, and every channel shows by default. An error
always shows. `log::set_channels "-* +deploy"` shows only `deploy`'s lines.

### `log::is_channel_enabled`

```bash
log::is_channel_enabled <channel>
```

Returns 0 when the rules show the lines of `<channel>` (errors always show).

### `log::format`

```bash
log::format <level> <channel> <number> <message>
```

Prints one line on stdout, as `<channel>: <level>: <message>`;
[`log::log`](#loglog) sends it to stderr. It is the one log function meant to
be replaced: define a function of the same name after loading the core, and
the last definition wins.

```bash
log::format() {
    printf '%s | %s\n' "$2" "$4"
}
```

`<number>` is the channel's rank among the channels registered with
[`log::channel`](#logchannel), from 0, and empty for any other channel; use it
to give each channel a distinct color. Levels and rules are applied before
`log::format` is called. A replacement returns 0, even for a line it drops: a
script under `set -e` would stop on 1.

## Version

### `cairn::version`

```bash
cairn::version
```

Prints the version of the release the core comes from, such as `0.1.0`. A core
copied from `main` prints the latest release's version.

### `cairn::assert_version`

```bash
cairn::assert_version <version>
```

Checks that the core is at least `<version>`, a `MAJOR.MINOR.PATCH`. A package
that needs a recent core calls it at its top.

Exits when the core is older.

### `cairn::semver::is_valid`

```bash
cairn::semver::is_valid <text>
```

Returns 0 when `<text>` is a `MAJOR.MINOR.PATCH` of numbers without leading
zeros, such as `4.47.1`, and 1 otherwise: `v4.47.1`, `4.47` and `4.47.1-rc1`
aren't.

### `cairn::semver::is_older`

```bash
cairn::semver::is_older <version> <other>
```

Returns 0 when `<version>` is lower than `<other>`, and 1 when it is the same or
higher. Each number counts on its own: `4.9.0` is older than `4.47.1`.

```bash
if cairn::semver::is_older "${found}" 4.47.1; then
    log::error "yq ${found} is too old: 4.47.1 or later is needed"
fi
```

Returns 2 and logs an error when either one isn't
[valid](#cairnsemveris_valid), so a typo isn't taken for "not older".
