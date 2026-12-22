# Changelog

Versions of the core and of the official package (`fancy-logger`).

## [Unreleased]

### Changed
- Core: **breaking:** the `require::` functions move to `cairn::`. The old
  names are gone; `require` itself doesn't change.
  - `require::module` is now `cairn::require`.
  - `require::add_path` is now `cairn::add_path`.
  - `require::bin` is now `cairn::require_bin`. Replace every use: a leftover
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

[Unreleased]: https://github.com/squrious/cairn/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/squrious/cairn/releases/tag/v0.1.0
