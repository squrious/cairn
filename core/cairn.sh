#!/usr/bin/env bash
# Copyright (c) 2026 Nicolas Rigaud
# SPDX-License-Identifier: MIT

# Returns 0 when this file is executed: Bash calls its top level `main`, and
# `source` when it is sourced. $0 would be wrong for `bash -c`.
__cairn::is_executed() {
    [[ "${FUNCNAME[1]:-}" == main ]]
}

# A second source in the same process keeps the first load's state. The guard
# holds the PID: a child process that inherited it must still load the core. So
# must an executed core, which `exec` starts with the same PID.
if [[ "${__CAIRN_LOADED:-}" == "$$" ]] && ! __cairn::is_executed; then
    return 0
fi
__CAIRN_LOADED=$$

# ---------------------------------------------------------------------------
# Cairn
# ---------------------------------------------------------------------------

# Reserved: the latest release's version.
declare -g __CAIRN_VERSION="0.2.0"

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

    if ! cairn::semver::is_valid "$1"; then
        log::error "'$1' is not a version: expected MAJOR.MINOR.PATCH"
        exit 1
    fi

    if cairn::semver::is_older "${__CAIRN_VERSION}" "$1"; then
        log::error "cairn ${__CAIRN_VERSION} is too old: ${1} or later is needed"
        exit 1
    fi
}

# cairn::semver::is_valid <text>
#
# Returns 0 when <text> is a MAJOR.MINOR.PATCH, 1 otherwise.
cairn::semver::is_valid() {
    # No leading zeros: Bash would read them as octal.
    local number='(0|[1-9][0-9]*)'
    [[ "${1?text}" =~ ^${number}\.${number}\.${number}$ ]]
}

# cairn::semver::is_older <version> <other>
#
# Returns 0 when <version> is lower than <other>, 1 when it isn't, and 2 when
# either one isn't a MAJOR.MINOR.PATCH.
cairn::semver::is_older() {
    local version
    for version in "${1?version}" "${2?other}"; do
        cairn::semver::is_valid "${version}" && continue
        local LOG_CHANNEL="cairn"
        log::error "'${version}' is not a version: expected MAJOR.MINOR.PATCH"
        return 2
    done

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

# Logs an error and returns 1 when <name> can't be a package's.
__cairn::check_package_name() {
    local LOG_CHANNEL="cairn"

    # No `_`: two names must not map to one namespace.
    if [[ ! "${1}" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
        log::error "invalid package name '${1}'"
        return 1
    fi

    case "${1}" in
        log|require|cairn)
            log::error "package name '${1}' is reserved by the core"
            return 1
            ;;
    esac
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

    __cairn::check_package_name "${pkg}" || return 1

    case "/${name}/" in
        *//*|*/../*|*/./*)
            log::error "'${1}' must name a file inside package '${pkg}'"
            return 1
            ;;
    esac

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

    if [[ -n "${__CAIRN_PACKAGES_FILE}" ]] && ! __cairn::packages::is_installed; then
        local command
        printf -v command 'cd %q && bash %q install' "${__CAIRN_PACKAGES_FILE%/*}/" "${__CAIRN_PACKAGES_CORE}"
        log::error "'${name}' not found: the packages are not installed, or ${__CAIRN_PACKAGES_FILE} changed since. Run: ${command}"
        return 1
    fi

    local list="no folder registered with cairn::path::register"
    if (( ${#__CAIRN_REQUIRE_PATHS[@]} > 0 )); then
        printf -v list '%s, ' "${__CAIRN_REQUIRE_PATHS[@]}"
        list="${list%, }"
    fi
    log::error "'${name}' not found in: ${list}${__CAIRN_PACKAGES_NO_FILE:+ (${__CAIRN_PACKAGES_NO_FILE})}"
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

    if ! __cairn::absolute_from "${caller}" "${1}"; then
        log::error "'${caller}' is not found from '${__CAIRN_REQUIRE_START_DIR}': source the core before any cd"
        return 1
    fi
}

# Sets __CAIRN_REQUIRE_RESOLVED to the relative <path>, made absolute from the
# folder of <file>, or from the current directory when <file> is empty, and
# normalized. Returns 1 when a relative <file> can't be located.
__cairn::absolute_from() {
    local file="${1}" dir="${PWD}"

    if [[ "${file}" == /* ]]; then
        dir="${file%/*}"
    elif [[ -n "${file}" ]]; then
        # A relative file missing from here means a cd ran before the core
        # loaded, and Bash keeps no record of where it started.
        [[ -f "${__CAIRN_REQUIRE_START_DIR%/}/${file}" ]] || return 1
        dir="${__CAIRN_REQUIRE_START_DIR}"
        [[ "${file}" == */* ]] && dir="${dir%/}/${file%/*}"
    fi

    __cairn::normalize "${dir%/}/${2}"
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

# ---------------------------------------------------------------------------
# Packages
# ---------------------------------------------------------------------------

# Reserved: the project's cairn_packages.txt, empty when there is none. Its
# packages are installed in the folder of the same name without `.txt`.
declare -g __CAIRN_PACKAGES_FILE=""

# Reserved: why there is no such file, for the errors.
declare -g __CAIRN_PACKAGES_NO_FILE=""

# Reserved: the absolute path of this file, for the errors.
declare -g __CAIRN_PACKAGES_CORE=""

# cairn::packages::install
#
# Downloads the packages the project's cairn_packages.txt declares, and those
# they need, into the cairn_packages/ folder next to it. Writes the SHA-256 of
# each file in cairn_packages.lock, and refuses a file that no longer matches it.
# Does nothing when neither file has changed since the last install. `require`
# finds the packages right after. Returns 1 when it fails; the previous install then stays, unless the
# failure happened while replacing it. Needs curl, sha256sum or shasum, and tar
# for an archive.
cairn::packages::install() {
    local LOG_CHANNEL="cairn"

    if [[ -z "${__CAIRN_PACKAGES_FILE}" ]]; then
        log::error "nothing to install: ${__CAIRN_PACKAGES_NO_FILE}"
        return 1
    fi

    local dir="${__CAIRN_PACKAGES_FILE%.txt}"
    if __cairn::packages::is_installed && __cairn::packages::is_same "${dir}.lock" "${dir}/.lock"; then
        log::info "the packages of ${__CAIRN_PACKAGES_FILE} are up to date"
    else
        log::info "installing the packages of ${__CAIRN_PACKAGES_FILE}"
        # A subshell: a missing command exits, and nothing leaks to the caller.
        ( __cairn::packages::replace ) || return 1
    fi

    cairn::path::register --append "${dir}"
}

# Finds the project's cairn_packages.txt, going up from the folder of <file>, or
# from the current directory when it is empty, and registers its packages when
# they are installed. Never fails: a script that needs none must still run.
__cairn::packages::locate() {
    local core="${BASH_SOURCE[0]}"
    [[ "${core}" == /* ]] || core="${PWD%/}/${core}"
    __cairn::normalize "${core}"
    __CAIRN_PACKAGES_CORE="${__CAIRN_REQUIRE_RESOLVED}"

    if ! __cairn::absolute_from "${1}" .; then
        __CAIRN_PACKAGES_NO_FILE="cairn_packages.txt can't be searched: '${1}' is not found from '${__CAIRN_REQUIRE_START_DIR}', source the core before any cd"
        return 0
    fi

    local start="${__CAIRN_REQUIRE_RESOLVED}"
    local dir="${start%/}"
    while [[ ! -f "${dir}/cairn_packages.txt" ]]; do
        if [[ -z "${dir}" ]]; then
            __CAIRN_PACKAGES_NO_FILE="no cairn_packages.txt in or above ${start}"
            return 0
        fi
        dir="${dir%/*}"
    done

    __CAIRN_PACKAGES_FILE="${dir}/cairn_packages.txt"
    if __cairn::packages::is_installed; then
        cairn::path::register --append "${dir}/cairn_packages"
    fi
}

# Returns 0 when the last install was for the declarations as they are now. It
# only compares texts: loading code must stay fast.
__cairn::packages::is_installed() {
    __cairn::packages::is_same "${__CAIRN_PACKAGES_FILE}" "${__CAIRN_PACKAGES_FILE%.txt}/.installed"
}

# Returns 0 when two files exist and hold the same text.
__cairn::packages::is_same() {
    local first="" second=""
    [[ -r "${1}" && -r "${2}" ]] || return 1

    # `read` returns 1 at the end of the file.
    IFS= read -r -d '' first < "${1}" || :
    IFS= read -r -d '' second < "${2}" || :
    [[ "${first}" == "${second}" ]]
}

# Installs the packages, in a subshell. Everything is downloaded and checked
# before the previous install is touched.
__cairn::packages::replace() {
    # The caller's options must not change how this runs.
    set +ef
    shopt -s nullglob dotglob
    shopt -u failglob
    IFS=$' \t\n'

    local dir="${__CAIRN_PACKAGES_FILE%.txt}" lock="${__CAIRN_PACKAGES_FILE%.txt}.lock"
    cairn::assert_bin curl
    mkdir -p "${dir}" || return 1
    # Global: the trap runs once the function has returned.
    __CAIRN_PACKAGES_TMP="$(mktemp -d "${dir}/.tmp.XXXXXX")" || return 1
    trap 'rm -rf "${__CAIRN_PACKAGES_TMP}"' EXIT

    # Copied before it is read: a change made meanwhile asks for a new install.
    cp "${__CAIRN_PACKAGES_FILE}" "${__CAIRN_PACKAGES_TMP}/.installed" || return 1

    local -A versions=() locked=()
    __cairn::packages::read_lock "${lock}" || return 1
    __cairn::packages::resolve || return 1

    # Sorted: the order of the declarations must not change the file.
    LC_ALL=C sort "${__CAIRN_PACKAGES_TMP}/hashes" > "${__CAIRN_PACKAGES_TMP}/.lock" || return 1
    if ! __cairn::packages::is_same "${lock}" "${__CAIRN_PACKAGES_TMP}/.lock"; then
        cp "${__CAIRN_PACKAGES_TMP}/.lock" "${lock}" || return 1
        log::info "updated ${lock}: commit it with cairn_packages.txt"
    fi

    # From here to the last line, `require` reports the packages as missing.
    rm -f "${dir}/.installed" || return 1
    local entry
    for entry in "${dir}"/*; do
        [[ "${entry}" == "${__CAIRN_PACKAGES_TMP}" ]] || rm -rf "${entry}" || return 1
    done

    local name
    for name in "${!versions[@]}"; do
        entry="${__CAIRN_PACKAGES_TMP}/${name}-${versions["${name}"]}/${name}"
        [[ -d "${entry}" ]] || entry+=.sh
        mv "${entry}" "${dir}/" || return 1
        log::info "${name} ${versions["${name}"]} installed"
    done
    mv "${__CAIRN_PACKAGES_TMP}/.lock" "${dir}/.lock" || return 1
    mv "${__CAIRN_PACKAGES_TMP}/.installed" "${dir}/.installed"
}

# Sets `locked`, the caller's, to the SHA-256 of each "<name> <version>" of the
# lock, if there is one.
__cairn::packages::read_lock() {
    [[ -f "${1}" ]] || return 0

    local line
    while IFS= read -r line || [[ -n "${line}" ]]; do
        # Such as the marks of a merge conflict.
        if [[ ! "${line}" =~ ^([a-z0-9-]+\ [0-9.]+)\ ([0-9a-f]{64})$ ]]; then
            log::error "${1} has an invalid line: '${line}'"
            return 1
        fi
        locked["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
    done < "${1}"
}

# Downloads every declared version, then what the packages declare, and sets
# `versions`, the caller's, to the one to install of each package. A superseded
# version counts too, so the result doesn't depend on the order.
__cairn::packages::resolve() {
    local -A urls=() seen=() users=() project=()
    local name version url user previous

    : > "${__CAIRN_PACKAGES_TMP}/declared" || return 1
    : > "${__CAIRN_PACKAGES_TMP}/hashes" || return 1
    __cairn::packages::read "the project" "${__CAIRN_PACKAGES_FILE}" || return 1

    # The file grows while it is read.
    while IFS=$'\t' read -r -u 3 name version url user; do
        previous="${versions["${name}"]:-}"

        if [[ "${user}" == "the project" ]]; then
            if [[ -n "${previous}" ]]; then
                log::error "the project declares ${name} twice"
                return 1
            fi
            project["${name}"]="${version}"
        fi

        if [[ -n "${previous}" ]]; then
            if [[ "${urls["${name}"]}" != "${url}" ]]; then
                log::error "${name} has two sources: ${urls["${name}"]} (${users["${name}"]}) and ${url} (${user})"
                return 1
            fi
            if ! __cairn::packages::are_compatible "${previous}" "${version}"; then
                log::error "${name} is needed in two incompatible versions: ${previous} (${users["${name}"]}) and ${version} (${user})"
                return 1
            fi
        fi

        if [[ -n "${project["${name}"]:-}" ]] && cairn::semver::is_older "${project["${name}"]}" "${version}"; then
            log::error "the project declares ${name} ${project["${name}"]}, but ${user} needs ${version}: raise it in ${__CAIRN_PACKAGES_FILE}"
            return 1
        fi

        [[ -z "${seen["${name} ${version}"]:-}" ]] || continue
        seen["${name} ${version}"]=1

        __cairn::packages::download "${name}" "${version}" "${url}" "${user}" || return 1

        if [[ -z "${previous}" ]] || cairn::semver::is_older "${previous}" "${version}"; then
            versions["${name}"]="${version}"
            urls["${name}"]="${url}"
            users["${name}"]="${user}"
        fi
    done 3< "${__CAIRN_PACKAGES_TMP}/declared"
}

# Returns 0 when a version can replace the other: same major, or same 0.minor.
__cairn::packages::are_compatible() {
    [[ "${1%%.*}" == "${2%%.*}" ]] || return 1
    [[ "${1%%.*}" != 0 || "${1%.*}" == "${2%.*}" ]]
}

# Reads the declarations of <user>, in <file>: a "<name> <version> <url>" per
# line, besides blank lines and `#` comments.
__cairn::packages::read() {
    local line name version url rest problem number=0

    while IFS= read -r line || [[ -n "${line}" ]]; do
        number=$(( number + 1 ))
        read -r name version url rest <<< "${line}"
        [[ -n "${name}" && "${name}" != "#"* ]] || continue

        problem=""
        if [[ -z "${url}" || -n "${rest}" ]]; then
            problem="expected '<name> <version> <url>', got '${line}'"
        elif ! __cairn::check_package_name "${name}"; then
            problem="'${name}' can't be a package"
        elif ! cairn::semver::is_valid "${version}"; then
            problem="'${version}' is not a version: expected MAJOR.MINOR.PATCH"
        elif [[ ! "${url}" =~ ^(https|file)://.+(\.sh|\.tar\.gz)$ ]]; then
            problem="'${url}' is not an https:// or file:// URL ending in .sh or .tar.gz"
        fi
        if [[ -n "${problem}" ]]; then
            log::error "cairn_packages.txt, line ${number} (${1}): ${problem}"
            return 1
        fi

        printf '%s\t%s\t%s\t%s\n' "${name}" "${version}" "${url}" "${1}" >> "${__CAIRN_PACKAGES_TMP}/declared"
    done < "${2}"
}

# Downloads one version, checks it against `locked`, unpacks it in
# <name>-<version>/, and reads what it declares: <name> <version> <url> <user>.
__cairn::packages::download() {
    local name="${1}" version="${2}" url="${3}" user="${4}"
    local label="${name} ${version}" from="${url//\{version\}/${version}}"
    local file="${__CAIRN_PACKAGES_TMP}/download" unpacked="${__CAIRN_PACKAGES_TMP}/${name}-${version}"

    log::debug "downloading ${label} from ${from}"
    # No redirect to a file:// URL.
    if ! curl -fsSL --globoff --proto '=https,file' --proto-redir '=https' -o "${file}" "${from}"; then
        log::error "can't download ${label} (${user}) from ${from}"
        return 1
    fi

    local expected="${locked["${label}"]:-}" actual
    actual="$(__cairn::packages::sha256 "${file}")" || return 1
    if [[ -n "${expected}" && "${actual}" != "${expected}" ]]; then
        log::error "${label} is not the file that was locked: expected SHA-256 ${expected}, got ${actual} from ${from}. If you trust the new one, delete the line of ${label} in ${__CAIRN_PACKAGES_FILE%.txt}.lock"
        return 1
    fi
    printf '%s %s\n' "${label}" "${actual}" >> "${__CAIRN_PACKAGES_TMP}/hashes" || return 1

    mkdir "${unpacked}" || return 1
    if [[ "${url}" == *.sh ]]; then
        mv "${file}" "${unpacked}/${name}.sh"
        return
    fi

    cairn::assert_bin tar
    if ! tar -xzf "${file}" --no-same-owner -C "${unpacked}" || [[ ! -f "${unpacked}/${name}/index.sh" ]]; then
        log::error "the archive of ${label} has no ${name}/index.sh"
        return 1
    fi
    if [[ -f "${unpacked}/${name}/cairn_packages.txt" ]]; then
        __cairn::packages::read "${label}" "${unpacked}/${name}/cairn_packages.txt"
    fi
}

# Prints the SHA-256 of <file>.
__cairn::packages::sha256() {
    local hash
    # macOS has no sha256sum.
    if command -v sha256sum >/dev/null 2>&1; then
        hash="$(sha256sum < "${1}")" || return 1
    else
        cairn::assert_bin shasum
        hash="$(shasum -a 256 < "${1}")" || return 1
    fi
    printf '%s\n' "${hash%% *}"
}

# ---------------------------------------------------------------------------
# Start
# ---------------------------------------------------------------------------

# Runs the core as a command.
__cairn::run() {
    local usage="usage: cairn.sh install
Installs the packages declared in the cairn_packages.txt of the current directory
or of the nearest folder above it."

    case "$*" in
        install) cairn::packages::install ;;
        -h|--help) printf '%s\n' "${usage}" ;;
        *) printf '%s\n' "${usage}" >&2; return 2 ;;
    esac
}

__cairn::packages::locate "${BASH_SOURCE[1]:-}"

# An `if`: sourcing the core must return 0.
if __cairn::is_executed; then
    __cairn::run "$@"
    exit
fi
