# fancy-logger

A bracketed look for Cairn's log lines, colored in a terminal. It replaces
`log::format`, so
`require fancy-logger` is all it takes: every `log::info`, `log::error`… of
your script and of the packages it loads goes through it. It changes how a
line looks; which lines show is set with the core's `log::set_level` and
`log::set_channels`.

```bash
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "${HERE}/lib/cairn.sh"
require::add_path "${HERE}/lib"     # holds fancy-logger.sh
require fancy-logger

log::channel deploy
log::set_channels "-db"            # db's lines are noise here; its errors still show
fancy_logger::colors auto           # the default
```

A line reads `[channel] [LEVEL] message`, in a terminal or not. Colors only
add escape codes on top: the channel in its own color and the level in the
level's (red for an error, green for info…); the message is never colored. So
a pipe or a log file holds the same text as the terminal:

```console
$ ./deploy.sh                       # in a terminal, colored
[deploy] [INFO] starting
[db] [ERROR] connection refused
$ ./deploy.sh 2>&1 | cat            # not a terminal: same lines, no colors
[deploy] [INFO] starting
[db] [ERROR] connection refused
```

## Installing

Copy the package into your project's `lib/`, next to `cairn.sh`, and register
that folder with `require::add_path "${HERE}/lib"`. Take both from the same
release: the package doesn't check the core's version.

```bash
curl -fsSL https://github.com/squrious/cairn/releases/latest/download/fancy-logger.sh -o lib/fancy-logger.sh
```

## Channel rules

They are the core's: `log::set_channels` and `log::is_channel_enabled` filter
the lines before `log::format` runs, so this package only ever colors lines
that show.

## Colors

`fancy_logger::colors on|off|auto` (an unknown mode is an error, and the
previous one stays):

- `on` and `off` always apply;
- `auto`, the default, colors a line when stderr is a terminal and `NO_COLOR`
  is unset or empty ([no-color.org](https://no-color.org)). It checks at each
  line, so redirecting stderr later is honored.

A channel's color is chosen once: channels registered with `log::channel` take
a palette color in registration order, so the first 20 never share one and a
channel looks the same in every subshell. A channel never registered takes a
color from a hash of its name; two of them may share a color, and the name is
printed anyway.

## Limits

It replaces `log::format`, and there is one `log::format`: it can't be
combined with another replacement. The last one loaded wins.
