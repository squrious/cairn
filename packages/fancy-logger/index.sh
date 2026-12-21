#!/usr/bin/env bash

log::channel fancy-logger

# Reserved: on, off or auto, as set by fancy_logger::colors.
declare -g __FANCY_LOGGER_COLORS=auto

# Reserved: the colors of channel tags.
declare -ga __FANCY_LOGGER_PALETTE=(
    $'\e[38;5;39m'   # sky blue
    $'\e[38;5;135m'  # purple
    $'\e[38;5;214m'  # amber
    $'\e[38;5;45m'   # turquoise
    $'\e[38;5;99m'   # violet
    $'\e[38;5;154m'  # yellow green
    $'\e[38;5;27m'   # deep blue
    $'\e[38;5;213m'  # light pink
    $'\e[38;5;33m'   # blue
    $'\e[38;5;208m'  # dark orange
    $'\e[38;5;105m'  # medium purple
    $'\e[38;5;48m'   # spring green
    $'\e[38;5;93m'   # indigo
    $'\e[38;5;215m'  # peach
    $'\e[38;5;75m'   # cornflower blue
    $'\e[38;5;141m'  # lavender
    $'\e[38;5;80m'   # steel blue
    $'\e[38;5;222m'  # gold
    $'\e[38;5;63m'   # slate blue
    $'\e[38;5;152m'  # powder blue
)

# Reserved: level -> color.
declare -gA __FANCY_LOGGER_LEVEL_COLORS=(
    [error]=$'\e[31m'
    [warning]=$'\e[33m'
    [notice]=$'\e[36m'
    [info]=$'\e[32m'
    [debug]=$'\e[2m'
)

# fancy_logger::colors on|off|auto
#
# Sets when lines are colored. `auto`, the default, colors them when stderr is
# a terminal and NO_COLOR is unset or empty. Returns 1 for an unknown mode,
# which leaves the mode as it was.
fancy_logger::colors() {
    case "${1:?mode}" in
        on|off|auto) __FANCY_LOGGER_COLORS="$1" ;;
        *)
            log::error "unknown color mode '$1' (on, off or auto)"
            return 1
            ;;
    esac
}

# Apart so tests can replace it: their stderr is never a terminal.
__fancy_logger::stderr_is_tty() { [[ -t 2 ]]; }

# Checked at each line: a script may redirect stderr after loading.
__fancy_logger::use_colors() {
    case "${__FANCY_LOGGER_COLORS}" in
        on) return 0 ;;
        off) return 1 ;;
    esac
    [[ -z "${NO_COLOR:-}" ]] && __fancy_logger::stderr_is_tty
}

# log::format <level> <channel> <number> <message>
#
# Replaces the core's: prints `[channel] [LEVEL] message`. Colors only add
# escape codes, so the text is the same with or without them.
log::format() {
    local level="${1:?level}" channel="${2:?channel}" number="${3-}" message="${4-}"

    if ! __fancy_logger::use_colors; then
        printf '[%s] [%s] %s\n' "${channel}" "${level^^}" "${message}"
        return
    fi

    # A registered channel takes the palette color of its number, so the
    # first 20 differ; any other one, a color from a hash of its name.
    local i code
    if [[ -z "${number}" ]]; then
        number=0
        for (( i=0; i < ${#channel}; i++ )); do
            printf -v code '%d' "'${channel:i:1}"
            (( number += code ))
        done
    fi

    printf '%s[%s]%s %s[%s]%s %s\n' \
        "${__FANCY_LOGGER_PALETTE[number % ${#__FANCY_LOGGER_PALETTE[@]}]}" "${channel}" $'\e[0m' \
        "${__FANCY_LOGGER_LEVEL_COLORS["${level}"]:-}" "${level^^}" $'\e[0m' \
        "${message}"
}
