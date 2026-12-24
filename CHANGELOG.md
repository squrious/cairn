# Changelog

Versions of the core and of the official packages (`fancy-logger`,
`validator`).

## [Unreleased]

### Added
- validator: a new official package that checks a YAML document against a
  schema and lists the errors, with the built-in constraints `not_null`,
  `enum`, `exactly_one_of`, `type`, `min_length`, `max_length`, `min`, `max`
  and `pattern`. It needs Cairn 0.3.0 and mikefarah's yq v4.47.1 or later. The
  release publishes it as `validator.tar.gz`; its bashunit assertions load with
  `require validator/bashunit/assertions`.
- Core: `cairn::semver::is_valid` checks that a text is a `MAJOR.MINOR.PATCH`,
  and `cairn::semver::is_older` compares two of them.
- Core: the docs put the assertions that a package shares with other packages'
  tests in its `bashunit/` folder, which may call bashunit, instead of
  `tests/`, which an archive may leave out.

### Changed
- Core: the repository is now `squrious/cairn.sh`. GitHub redirects the old
  URLs, but update them in your install commands, `mise.toml` and
  `cairn_packages.txt`.

## [0.2.0] - 2026-12-22

### Added
- Core: `cairn::assert_version` exits when the core is older than a version.
- Core: external packages. A project lists them in `cairn_packages.txt` (name,
  version, URL), installs them with `bash lib/cairn.sh install` or
  `cairn::packages::install`, and loads them with `require`. A package's archive
  lists its own dependencies the same way. `cairn_packages.lock`, written by the
  install, holds the SHA-256 of each file.

### Changed
- Core: **breaking:** the `require::` functions move to `cairn::`. The old
  names are gone; `require` itself doesn't change.
  - `require::module` is now `cairn::require`.
  - `require::add_path` is now `cairn::path::register`, and the order is
    reversed: the last folder registered is searched first, as when prepending
    to `PATH`. `--append` puts a folder last. A script that registers one
    folder only needs the new name.
  - `require::bin` is now `cairn::assert_bin`. Replace every use: a leftover
    `require::bin yq && { … }` skips its check without stopping the load.
- Core: **breaking:** the core's own errors log on the channel `cairn` instead
  of `require`.

## [0.1.0] - 2026-12-21

### Added
- Core: `require`, `require::add_path`, `require::bin`, `log` (plain
  `<channel>: <level>: <message>` lines on stderr, `log::format` replaceable,
  channel rules with `log::set_channels` and `log::is_channel_enabled`; an
  error is never muted), `cairn::version`.
- `fancy-logger`: a `log::format` printing `[channel] [LEVEL] message`;
  `fancy_logger::colors` to color it (on, off, or auto: in a terminal without
  `NO_COLOR`).

[Unreleased]: https://github.com/squrious/cairn.sh/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/squrious/cairn.sh/releases/tag/v0.2.0
[0.1.0]: https://github.com/squrious/cairn.sh/releases/tag/v0.1.0
