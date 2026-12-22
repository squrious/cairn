#!/usr/bin/env bash
# Copyright (c) 2026 Nicolas Rigaud
# SPDX-License-Identifier: MIT

# A second source in the same process keeps the first load's state. The guard
# holds the PID: a child process that inherited it must still load the core.
[[ "${__CAIRN_LOADED:-}" == "$$" ]] && return 0
__CAIRN_LOADED=$$

# ---------------------------------------------------------------------------
# Cairn
# ---------------------------------------------------------------------------

# Reserved: the latest release's version.
declare -g __CAIRN_VERSION="0.1.0"

# cairn::version
#
# Prints the version of the release this file comes from.
cairn::version() {
    printf '%s\n' "${__CAIRN_VERSION}"
}

# cairn::assert_version <version>
#
# Exits when the core is older than <version>, a MAJOR.MINOR.PATCH.
cairn::assert_version() {
    local LOG_CHANNEL="cairn"

    if (( $# != 1 )); then
        log::error "cairn::assert_version takes one version, got $#"
        exit 1
    fi

    if ! __cairn::is_version "$1"; then
        log::error "'$1' is not a version: expected MAJOR.MINOR.PATCH"
        exit 1
    fi

    if __cairn::is_older "${__CAIRN_VERSION}" "$1"; then
        log::error "cairn ${__CAIRN_VERSION} is too old: ${1} or later is needed"
        exit 1
    fi
}

# Returns 0 when <text> is a MAJOR.MINOR.PATCH, without leading zeros: Bash
# would read them as octal.
__cairn::is_version() {
    local number='(0|[1-9][0-9]*)'
    [[ "${1}" =~ ^${number}\.${number}\.${number}$ ]]
}

# Returns 0 when <version> is lower than <other>.
__cairn::is_older() {
    local -a left right
    IFS=. read -ra left <<< "${1}"
    IFS=. read -ra right <<< "${2}"

    local i
    for i in 0 1 2; do
        (( left[i] == right[i] )) || { (( left[i] < right[i] )); return; }
    done
    return 1
}

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------

# Reserved: level -> rank.
declare -gA __CAIRN_LOG_LEVEL_RANKS=([error]=1 [warning]=2 [notice]=3 [info]=4 [debug]=5)

# Reserved: the log level.
declare -g __CAIRN_LOG_LEVEL=info

# Reserved: the channel of a line whose caller has none.
declare -g __CAIRN_LOG_DEFAULT_CHANNEL=app

# Reserved: the channel rules, one per item, as set by log::set_channels.
declare -ga __CAIRN_LOG_CHANNEL_RULES=()

# Reserved: source file -> channel, filled by log::channel.
declare -gA __CAIRN_LOG_FILE_CHANNELS=()

# Reserved: channel -> number, in registration order from 0.
declare -gA __CAIRN_LOG_CHANNEL_NUMBERS=()

# Logs an error and returns 0 when <name> holds whitespace: rules are split on
# it, so none could name such a channel.
__log::invalid_channel() {
    [[ "${1}" == *[[:space:]]* ]] || return 1
    LOG_CHANNEL=log log::error "channel name '${1}' contains whitespace"
}

# log::set_level <level>
#
# Sets the lowest level shown: error, warning, notice, info (the default) or
# debug. Returns 1 for an unknown level, which leaves the level as it was.
log::set_level() {
    local level="${1:?level}"

    if [[ -z "${__CAIRN_LOG_LEVEL_RANKS["${level}"]:-}" ]]; then
        LOG_CHANNEL=log log::error "unknown level '${level}'"
        return 1
    fi

    __CAIRN_LOG_LEVEL="${level}"
}

# log::get_level
#
# Prints the level.
log::get_level() {
    echo "${__CAIRN_LOG_LEVEL}"
}

# log::set_default_channel <name>
#
# Sets the channel of a line whose caller has none (`app` by default), trimmed.
# Returns 1 for a blank name or one with whitespace inside, which leaves the
# channel as it was.
log::set_default_channel() {
    local channel="${1:?channel}"

    channel="${channel#"${channel%%[![:space:]]*}"}"
    channel="${channel%"${channel##*[![:space:]]}"}"

    if [[ -z "${channel}" ]]; then
        LOG_CHANNEL=log log::error "default channel name is blank"
        return 1
    fi
    __log::invalid_channel "${channel}" && return 1

    __CAIRN_LOG_DEFAULT_CHANNEL="${channel}"
}

# log::get_default_channel
#
# Prints the default channel.
log::get_default_channel() {
    echo "${__CAIRN_LOG_DEFAULT_CHANNEL}"
}

# log::set_channels <rule>…
#
# Replaces the channel rules. A rule is `+name`, `-name`, `+*` or `-*`; a bare
# name means `+name`. Rules come as separate arguments or in one string split
# on whitespace. The last matching rule wins, every channel shows by default,
# and an error always shows.
log::set_channels() {
    # Split here, once, rather than at each log line.
    local rules
    printf -v rules '%s ' "$@"
    IFS=$' \t\n' read -ra __CAIRN_LOG_CHANNEL_RULES <<< "${rules}"
}

# log::is_channel_enabled <channel>
#
# Returns 0 when the rules show the lines of <channel>, errors aside.
log::is_channel_enabled() {
    local channel="${1:?channel}"
    local i part sign value

    for (( i=${#__CAIRN_LOG_CHANNEL_RULES[@]}-1; i >= 0; i--)); do
        part="${__CAIRN_LOG_CHANNEL_RULES[i]}"
        sign="${part:0:1}"

        if [[ "${sign}" == "+" || "${sign}" == "-" ]]; then
            value="${part:1}"
        else
            sign="+"
            value="${part}"
        fi

        if [[ "${value}" == "*" || "${value}" == "${channel}" ]]; then
            [[ "${sign}" == "-" ]] && return 1
            return 0
        fi
    done

    return 0
}

# log::channel <name>
#
# Sets the channel of the calling file: its top-level code and the functions it
# defines log on <name>, unless a function sets a local LOG_CHANNEL. Call it
# once, at the top of the file. Returns 1 for a missing name, a name with
# whitespace, or a call from outside a file.
log::channel() {
    if [[ -z "${1:-}" ]]; then
        local LOG_CHANNEL="log"
        log::error "log::channel needs a channel name"
        return 1
    fi
    __log::invalid_channel "$1" && return 1

    # Outside a file (`bash -c`, an interactive shell), the key would be empty.
    if [[ -z "${BASH_SOURCE[1]:-}" ]]; then
        local LOG_CHANNEL="log"
        log::error "log::channel must be called from a file"
        return 1
    fi

    __CAIRN_LOG_FILE_CHANNELS["${BASH_SOURCE[1]}"]="$1"
    # Numbered here, in the main shell, so subshells agree on the numbers.
    if [[ -z "${__CAIRN_LOG_CHANNEL_NUMBERS["$1"]:-}" ]]; then
        __CAIRN_LOG_CHANNEL_NUMBERS["$1"]="${#__CAIRN_LOG_CHANNEL_NUMBERS[@]}"
    fi
}

# log::format <level> <channel> <number> <message>
#
# Prints one log line on stdout, as `<channel>: <level>: <message>`; log::log
# sends it to stderr. Define a function of the same name after loading the core
# to change how lines look. <number> is the channel's registration order from
# 0, empty for a channel no file registered. A replacement returns 0, also for
# a line it drops: its status is log::log's.
log::format() {
    printf '%s: %s: %s\n' "${2:?channel}" "${1:?level}" "${4-}"
}

# log::log <level> <message>…
#
# Logs a line on stderr when the level and the channel rules show it. The
# channel is LOG_CHANNEL if set, else that of the nearest calling file that
# has one, else the default channel. The words of the message are joined with
# spaces. Returns 1 for an unknown level.
log::log() {
    local level="${1:?level}"; shift

    local rank="${__CAIRN_LOG_LEVEL_RANKS["${level}"]:-}"
    if [[ -z "${rank}" ]]; then
        LOG_CHANNEL=log log::error "unknown level '${level}'"
        return 1
    fi

    local max_rank="${__CAIRN_LOG_LEVEL_RANKS["${__CAIRN_LOG_LEVEL}"]}"
    (( rank <= max_rank )) || return 0

    local channel="${LOG_CHANNEL:-}" i
    if [[ -z "${channel}" ]]; then
        for (( i=1; i < ${#FUNCNAME[@]}; i++ )); do
            [[ "${FUNCNAME[$i]}" == log::* ]] && continue
            channel="${__CAIRN_LOG_FILE_CHANNELS["${BASH_SOURCE[$i]}"]:-}"
            [[ -n "${channel}" ]] && break
        done
        channel="${channel:-${__CAIRN_LOG_DEFAULT_CHANNEL}}"
    fi

    if [[ "${level}" != error ]]; then
        log::is_channel_enabled "${channel}" || return 0
    fi

    local message
    printf -v message '%s ' "$@"
    log::format "${level}" "${channel}" "${__CAIRN_LOG_CHANNEL_NUMBERS["${channel}"]:-}" "${message% }" >&2
}

# log::error|warning|notice|info|debug <message>…
#
# log::log at that level.
log::error()   { log::log error "$@"; }
log::warning() { log::log warning "$@"; }
log::notice()  { log::log notice "$@"; }
log::info()    { log::log info "$@"; }
log::debug()   { log::log debug "$@"; }

# ---------------------------------------------------------------------------
# Require
# ---------------------------------------------------------------------------

# Reserved: absolute path of each file `require` sourced, marked before
# sourcing so a cycle skips the file still loading.
declare -gA __CAIRN_REQUIRE_LOADED=()

# Reserved: the working directory when the core loads, which a relative entry
# script path is resolved against.
declare -g __CAIRN_REQUIRE_START_DIR="${PWD}"

# Reserved: the package folders, in search order.
declare -ga __CAIRN_REQUIRE_PATHS=()

# Reserved: the result of the last path lookup. A variable rather than output,
# since capturing output with `$(…)` costs a fork per `require`.
declare -g __CAIRN_REQUIRE_RESOLVED=""

# cairn::assert_bin <command>
#
# Exits when <command> is neither on PATH nor a function, so a module can check
# a command's flavor right after it: `cairn::assert_bin yq && { … }`.
cairn::assert_bin() {
    local LOG_CHANNEL="cairn"

    if (( $# != 1 )); then
        log::error "cairn::assert_bin takes one command, got $#"
        exit 1
    fi

    # `command -v` finds functions too, so a test's mock passes.
    if ! command -v "$1" >/dev/null 2>&1; then
        log::error "missing required command: $1"
        exit 1
    fi
}

# cairn::path::register [--append] <folder>
#
# Registers a folder `require` looks names up in, before those already
# registered, or after them with --append. Registering a folder again does
# nothing. A relative path is relative to the calling file. Exits when <folder>
# is not a directory.
cairn::path::register() {
    local LOG_CHANNEL="cairn" append=""

    if [[ "${1:-}" == --append ]]; then
        append=1
        shift
    elif [[ "${1:-}" == -* ]]; then
        log::error "cairn::path::register: unknown option '$1'"
        exit 1
    fi

    if (( $# != 1 )); then
        log::error "cairn::path::register takes one folder, got $#"
        exit 1
    fi

    __CAIRN_REQUIRE_RESOLVED=""
    if [[ -n "$1" ]]; then
        __cairn::absolute "$1" || exit 1
    fi

    local abs="${__CAIRN_REQUIRE_RESOLVED}"
    if [[ ! -d "${abs}" ]]; then
        log::error "package path '${abs}' is not a directory"
        exit 1
    fi

    local existing
    for existing in "${__CAIRN_REQUIRE_PATHS[@]}"; do
        [[ "${existing}" == "${abs}" ]] && return 0
    done

    if [[ -n "${append}" ]]; then
        __CAIRN_REQUIRE_PATHS+=("${abs}")
    else
        __CAIRN_REQUIRE_PATHS=("${abs}" "${__CAIRN_REQUIRE_PATHS[@]}")
    fi
    log::debug "package path '${abs}' registered"
}

# Sets __CAIRN_REQUIRE_RESOLVED to the absolute <path> with its `.`, `..` and
# empty segments resolved as text, as `cd -L` does.
__cairn::normalize() {
    case "${1}/" in
        */./*|*/../*|*//*) ;;
        *) __CAIRN_REQUIRE_RESOLVED="${1}"; return 0 ;;
    esac

    local rest="${1#/}" part
    local -a kept=()

    while [[ -n "${rest}" ]]; do
        part="${rest%%/*}"
        if [[ "${rest}" == */* ]]; then rest="${rest#*/}"; else rest=""; fi
        case "${part}" in
            ''|.) ;;
            ..) (( ${#kept[@]} == 0 )) || unset "kept[${#kept[@]}-1]" ;;
            *) kept+=("${part}") ;;
        esac
    done

    local IFS=/
    __CAIRN_REQUIRE_RESOLVED="/${kept[*]}"
}

# Sets __CAIRN_REQUIRE_RESOLVED to the file a name stands for: <name>.sh or
# <name>/index.sh in the first package folder holding one. The first segment
# of <name> is the package.
__cairn::find() {
    __CAIRN_REQUIRE_RESOLVED=""
    local name="${1:-}"
    name="${name%.sh}"
    local LOG_CHANNEL="cairn"
    local pkg="${name%%/*}"

    # No `_`: two names must not map to one namespace.
    if [[ ! "${pkg}" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
        log::error "invalid package name '${pkg}'"
        return 1
    fi

    case "${pkg}" in
        log|require|cairn)
            log::error "package name '${pkg}' is reserved by the core"
            return 1
            ;;
    esac

    case "/${name}/" in
        *//*|*/../*|*/./*)
            log::error "'${1}' must name a file inside package '${pkg}'"
            return 1
            ;;
    esac

    if [[ ${#__CAIRN_REQUIRE_PATHS[@]} -eq 0 ]]; then
        log::error "no package path registered: call cairn::path::register first"
        return 1
    fi

    local path
    for path in "${__CAIRN_REQUIRE_PATHS[@]}"; do
        if [[ -f "${path}/${name}.sh" && -f "${path}/${name}/index.sh" ]]; then
            log::error "'${name}' is ambiguous in ${path}: both ${name}.sh and ${name}/index.sh exist"
            return 1
        fi
        if [[ -f "${path}/${name}.sh" ]]; then
            __CAIRN_REQUIRE_RESOLVED="${path}/${name}.sh"
            return 0
        fi
        if [[ -f "${path}/${name}/index.sh" ]]; then
            __CAIRN_REQUIRE_RESOLVED="${path}/${name}/index.sh"
            return 0
        fi
    done

    local list
    printf -v list '%s, ' "${__CAIRN_REQUIRE_PATHS[@]}"
    log::error "'${name}' not found in: ${list%, }"
    return 1
}

# Sets __CAIRN_REQUIRE_RESOLVED to <path>, made absolute from the calling
# file's folder and normalized. Logs why it can't and returns 1.
__cairn::absolute() {
    local LOG_CHANNEL="cairn"

    if [[ "${1}" == /* ]]; then
        __cairn::normalize "${1}"
        return
    fi

    # The calling file is the first one outside the loader. Without one
    # (`bash -c`, an interactive shell), the current directory stands in.
    local caller="" i
    for (( i=1; i < ${#FUNCNAME[@]}; i++ )); do
        case "${FUNCNAME[$i]}" in
            require|cairn::*|__cairn::*) ;;
            *) caller="${BASH_SOURCE[$i]}"; break ;;
        esac
    done

    local dir="${PWD}"
    if [[ "${caller}" == /* ]]; then
        dir="${caller%/*}"
    elif [[ -n "${caller}" ]]; then
        # A relative caller missing from here means a cd ran before the core
        # loaded, and Bash keeps no record of where it started.
        if [[ ! -f "${__CAIRN_REQUIRE_START_DIR%/}/${caller}" ]]; then
            log::error "'${caller}' is not found from '${__CAIRN_REQUIRE_START_DIR}': source the core before any cd"
            return 1
        fi
        dir="${__CAIRN_REQUIRE_START_DIR}"
        [[ "${caller}" == */* ]] && dir="${dir%/}/${caller%/*}"
    fi

    __cairn::normalize "${dir%/}/${1}"
}

# Sets __CAIRN_REQUIRE_RESOLVED to the absolute file a `require` target stands
# for, or logs why there is none and returns 1.
__cairn::resolve() {
    __CAIRN_REQUIRE_RESOLVED=""
    local LOG_CHANNEL="cairn"

    case "${1}" in
        ./*|../*|/*) ;;
        *) __cairn::find "${1}"; return ;;
    esac

    __cairn::absolute "${1%.sh}.sh" || return 1
    if [[ ! -f "${__CAIRN_REQUIRE_RESOLVED}" ]]; then
        log::error "file '${__CAIRN_REQUIRE_RESOLVED}' not found"
        __CAIRN_REQUIRE_RESOLVED=""
        return 1
    fi
}

# cairn::require <name or path>
#
# Loads a file once. A name is looked up in the package folders: `greet` loads
# `greet.sh` or `greet/index.sh`, `greet/tests/assertions` loads that file of
# the package. A path starting with `./`, `../` or `/` is relative to the
# calling file. `.sh` is optional. The file sees no positional parameters, and
# the caller's `set` options are restored after it loads. Exits when the file
# can't be found or fails to load, that is returns non-zero.
cairn::require() {
    local -
    if (( $# != 1 )); then
        LOG_CHANNEL=cairn log::error "require takes one package name or file path, got $#"
        exit 1
    fi

    # Locals are prefixed: a top-level assignment in the module would
    # overwrite them.
    local __require_file __require_status
    __cairn::resolve "$1" || exit 1
    __require_file="${__CAIRN_REQUIRE_RESOLVED}"

    set --

    [[ -n "${__CAIRN_REQUIRE_LOADED["${__require_file}"]:-}" ]] && return 0
    __CAIRN_REQUIRE_LOADED["${__require_file}"]=1

    # Read on the left of `||`, so a failed load reaches the check below with
    # or without the caller's `set -e`.
    __require_status=0
    # shellcheck source=/dev/null
    . "${__require_file}" || __require_status=$?
    if (( __require_status != 0 )); then
        LOG_CHANNEL=cairn log::error "failed to load '${__require_file}'"
        exit 1
    fi

    LOG_CHANNEL=cairn log::debug "loaded '${__require_file}'"
}

# require <name or path>
#
# Same as cairn::require.
require() {
    cairn::require "$@"
}
