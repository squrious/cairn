#!/usr/bin/env bash
# shellcheck disable=SC2016 # the child shells expand the single-quoted scripts
# shellcheck disable=SC1091 # fixture modules are written at run time

function set_up() {
  require fancy-logger
  log::set_channels ""
  fancy_logger::colors off
  unset LOG_CHANNEL
  log::set_level info
  log::set_default_channel app

  # A test's stderr is never a terminal, so the package's check is replaced;
  # a test sets TEST_TERMINAL=yes to pretend it is.
  TEST_TERMINAL=no
  # shellcheck disable=SC2329 # called by the package
  __fancy_logger::stderr_is_tty() { [[ "${TEST_TERMINAL}" == yes ]]; }
}

# Runs a command and prints its stderr only.
# shellcheck disable=SC2069 # stdout is dropped on purpose
function stderr_of() { "$@" 2>&1 >/dev/null; }

# Spells ESC out: bashunit strips ANSI codes before comparing values, which
# would make every color look empty.
function spell_esc() { sed $'s/\e/ESC/g'; }

function strip_esc() { sed $'s/\e\\[[0-9;]*m//g'; }

function has_escape() { [[ "$1" == *$'\e'* ]] && echo yes || echo no; }

function log_from_web_channel() {
  # Read by log::log through dynamic scoping.
  # shellcheck disable=SC2034
  local LOG_CHANNEL=web
  log::info "$@"
}

# Writes a module that registers a channel (its name by default), then defines
# <name>::hello. The tests call it through hello_of, since the smoke test
# reads a literal `<name>::` as a package the file must require.
function make_module() {
  local dir="$1" name="$2" channel="${3:-$2}"
  cat > "${dir}/${name}.sh" <<MODULE
log::channel ${channel}
${name}::hello() { log::info "hello"; }
MODULE
}

# Prints the color escape sequence a channel's tag starts with, ESC spelled
# out.
function color_of_channel() {
  # Read by log::log through dynamic scoping.
  # shellcheck disable=SC2034
  local LOG_CHANNEL="$1"
  log::info hello 2>&1 | sed -e "s/\[$1\].*//" | spell_esc
}

# Runs a child process that logs on the given channels in order, and prints
# the color escape sequence the last one's tag starts with. The child starts
# from a clean environment so its state can't come from this process.
function last_channel_color_in_child() {
  env -i PATH="${PATH}" bash -c '
    . "$1"; shift
    require fancy-logger
    fancy_logger::colors on
    esc="$(printf "\033")"
    for LOG_CHANNEL in "$@"; do
      log::info hello 2>&1 | sed -e "s/\[${LOG_CHANNEL}\].*//" -e "s/${esc}/ESC/g"
    done | tail -n 1' _ "${TEST_BOOTSTRAP}" "$@"
}

# Sources the given module files in order in a clean child, then prints the
# ESC-spelled color of each <name>::hello tag, one per line, for every name
# passed after `--`. With `sub`, the function runs inside `$(…)`. The child
# starts clean so registrations from other tests can't shift the numbers.
function registered_colors_in_child() {
  local mode="$1"; shift
  env -i PATH="${PATH}" bash -c '
    mode="$1"; bootstrap="$2"; shift 2
    . "${bootstrap}"
    require fancy-logger
    fancy_logger::colors on
    while [[ "$1" != -- ]]; do . "$1"; shift; done; shift
    esc="$(printf "\033")"
    for name in "$@"; do
      if [[ "${mode}" == sub ]]; then
        out="$("${name}::hello" 2>&1)"
      else
        tmp="$(mktemp)"; "${name}::hello" 2>"${tmp}"; out="$(<"${tmp}")"; rm -f "${tmp}"
      fi
      printf "%s\n" "${out}" | sed -E -e "s/(${esc}\[[0-9;]*m).*/\1/" -e "s/${esc}/ESC/g"
    done' _ "${mode}" "${TEST_BOOTSTRAP}" "$@"
}

# Colors

function test_core_channel_rules_apply_with_colors() {
  fancy_logger::colors on
  log::set_channels "-web"

  assert_empty "$(stderr_of log_from_web_channel hello)"

  local out; out="$(LOG_CHANNEL=web stderr_of log::error hello | strip_esc)"
  assert_contains "[web]" "${out}"
  assert_contains "[ERROR]" "${out}"
}

function test_colors_off_prints_the_bracketed_line() {
  local out; out="$(stderr_of log::info hello)"

  assert_equals "[app] [INFO] hello" "${out}"
  assert_equals no "$(has_escape "${out}")"
}

# The layout is the package's style; colors are a layer on top of it.
function test_colors_only_add_escape_codes() {
  local plain colored
  plain="$(stderr_of log::error "hello world")"
  fancy_logger::colors on
  colored="$(stderr_of log::error "hello world")"

  assert_equals "${plain}" "$(strip_esc <<< "${colored}")"
}

function test_format_prints_on_stdout() {
  assert_equals "[app] [INFO] hi" "$(log::format info app "" hi)"
}

function test_colors_on_uses_the_bracketed_look() {
  fancy_logger::colors on
  local out; out="$(stderr_of log::info hello)"

  assert_equals yes "$(has_escape "${out}")"
  assert_equals "[app] [INFO] hello" "$(strip_esc <<< "${out}")"
}

function test_colors_on_never_colors_the_message() {
  fancy_logger::colors on
  local out; out="$(stderr_of log::info "hello world")"

  assert_equals "hello world" "${out##*$'\e[0m '}"
}

# The color mode, where stderr goes, NO_COLOR (`unset` for none), and how
# lines come out.
function provider_color_decisions() {
  bashunit::data_set "auto" "terminal" "unset" "colored"
  bashunit::data_set "auto" "pipe" "unset" "plain"
  bashunit::data_set "auto" "terminal" "1" "plain"
  bashunit::data_set "auto" "terminal" "" "colored"
  bashunit::data_set "on" "pipe" "1" "colored"
  bashunit::data_set "off" "terminal" "unset" "plain"
}

# @data_provider provider_color_decisions
function test_::1::_to_a_::2::_with_no_color_::3::_is_::4::() {
  if [[ "$2" == terminal ]]; then TEST_TERMINAL=yes; fi
  if [[ "$3" == unset ]]; then unset NO_COLOR; else export NO_COLOR="$3"; fi
  fancy_logger::colors "$1"

  local expected=no
  if [[ "$4" == colored ]]; then expected=yes; fi
  assert_equals "${expected}" "$(has_escape "$(stderr_of log::info hello)")"
}

function test_colors_rejects_an_unknown_mode() {
  local status=0
  fancy_logger::colors bright 2>/dev/null || status=$?

  assert_equals 1 "${status}"
  assert_equals "[fancy-logger] [ERROR] unknown color mode 'bright' (on, off or auto)" \
    "$(stderr_of fancy_logger::colors bright)"

  # The previous mode is kept.
  fancy_logger::colors on
  fancy_logger::colors bright 2>/dev/null || true
  assert_equals yes "$(has_escape "$(stderr_of log::info hello)")"
}

# log::format is public: a direct call with a level the core doesn't know must
# not stop a `set -u` script on the missing color.
function test_colors_on_accepts_an_unknown_level_under_set_u() {
  local out status=0
  out="$(env -i PATH="${PATH}" bash -c '
    . "$1"; set -u
    require fancy-logger
    fancy_logger::colors on
    log::format trace app "" hi' _ "${TEST_BOOTSTRAP}" 2>&1)" || status=$?

  assert_equals 0 "${status}"
  assert_equals "[app] [TRACE] hi" "$(strip_esc <<< "${out}")"
}

function test_error_level_is_red() {
  fancy_logger::colors on

  assert_contains "ESC[31m[ERROR]" "$(stderr_of log::error hello | spell_esc)"
}

function test_message_is_printed_as_given_with_colors() {
  fancy_logger::colors on
  local out; out="$(stderr_of log::info 'a\tb')"

  assert_equals 'a\tb' "${out##*$'\e[0m '}"
}

# Channel colors

# Covers unregistered channels: the color comes from the name alone, so the
# same channel gets the same color in every subshell.
function test_channel_colors_are_stable_across_subshells() {
  fancy_logger::colors on
  local first second
  first="$(color_of_channel colors_a)"
  second="$(color_of_channel colors_a)"

  assert_not_empty "${first}"
  assert_equals "${first}" "${second}"
}

# For unregistered channels the color is a function of the name: it must not
# depend on which channels were logged first in the process.
function test_unregistered_channel_color_does_not_depend_on_log_order() {
  local alone after_db
  alone="$(last_channel_color_in_child web)"
  after_db="$(last_channel_color_in_child db web)"

  assert_not_empty "${alone}"
  assert_equals "${alone}" "${after_db}"
}

function test_registered_channels_get_distinct_colors() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" abc
  make_module "${dir}" bca
  make_module "${dir}" cab

  # Anagrams share a hash color, so distinct colors prove registration order.
  fancy_logger::colors on
  assert_equals "$(color_of_channel abc)" "$(color_of_channel bca)"
  assert_equals "$(color_of_channel abc)" "$(color_of_channel cab)"

  local -a colors
  mapfile -t colors < <(registered_colors_in_child direct \
    "${dir}/abc.sh" "${dir}/bca.sh" "${dir}/cab.sh" -- abc bca cab)

  assert_not_empty "${colors[0]}"
  assert_not_empty "${colors[1]}"
  assert_not_empty "${colors[2]}"
  assert_not_equals "${colors[0]}" "${colors[1]}"
  assert_not_equals "${colors[0]}" "${colors[2]}"
  assert_not_equals "${colors[1]}" "${colors[2]}"
}

# The number is assigned at registration, in the main shell, so a subshell
# inherits it.
function test_registered_channel_keeps_its_color_in_a_subshell() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" abc
  make_module "${dir}" bca

  local direct subshell
  direct="$(registered_colors_in_child direct "${dir}/abc.sh" "${dir}/bca.sh" -- abc)"
  subshell="$(registered_colors_in_child sub "${dir}/abc.sh" "${dir}/bca.sh" -- abc)"

  assert_not_empty "${direct}"
  assert_equals "${direct}" "${subshell}"
}

function test_registering_a_channel_again_keeps_its_color() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  make_module "${dir}" db
  # A second file registering the same channel, after db took the next number.
  make_module "${dir}" again web

  local -a colors
  mapfile -t colors < <(registered_colors_in_child direct \
    "${dir}/web.sh" "${dir}/db.sh" "${dir}/again.sh" -- web db again)

  assert_not_empty "${colors[0]}"
  assert_not_equals "${colors[0]}" "${colors[1]}"
  assert_equals "${colors[0]}" "${colors[2]}"
}

function test_registered_colors_wrap_after_the_palette() {
  local dir; dir="$(bashunit::temp_dir)"
  local -a files names
  local i name
  for i in $(seq -w 1 21); do
    name="c${i}"
    make_module "${dir}" "${name}"
    files+=("${dir}/${name}.sh")
    names+=("${name}")
  done

  local -a colors
  mapfile -t colors < <(registered_colors_in_child direct "${files[@]}" -- "${names[@]}")

  assert_not_empty "${colors[20]}"
  assert_equals "${colors[0]}" "${colors[20]}"
  assert_not_equals "${colors[0]}" "${colors[1]}"
}
