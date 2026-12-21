# Changelog

Versions of the core and of the official package (`fancy-logger`).

## [Unreleased]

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
