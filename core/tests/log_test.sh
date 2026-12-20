#!/usr/bin/env bash
# shellcheck disable=SC2016 # the child shells expand the single-quoted scripts
# shellcheck disable=SC1091 # fixture modules are written at run time

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

# Runs a command and prints its stderr. The order of the redirections is the
# point: stderr goes where stdout was, then stdout is dropped.
# shellcheck disable=SC2069
function stderr_of() { "$@" 2>&1 >/dev/null; }

function set_up() {
  unset LOG_CHANNEL
  log::set_level info
  log::set_default_channel app
  log::set_channels ""
}

function log_from_web_channel() {
  # Read by log::log through dynamic scoping.
  # shellcheck disable=SC2034
  local LOG_CHANNEL=web
  log::info "$@"
}

function test_default_level_is_info() {
  assert_equals "info" "$(log::get_level)"
}

function test_set_level_changes_the_level() {
  log::set_level debug

  assert_equals "debug" "$(log::get_level)"
}

function test_log_level_env_is_ignored() {
  log::set_level warning
  # shellcheck disable=SC2034 # must not be read by log::get_level
  LOG_LEVEL=debug

  assert_equals "warning" "$(log::get_level)"
}

function test_debug_is_hidden_at_info_level() {
  assert_empty "$(stderr_of log::debug hello)"
}

function test_error_is_shown_at_info_level() {
  assert_equals "app: error: hello" "$(stderr_of log::error hello)"
}

function test_message_format_is_channel_level_message() {
  assert_equals "app: info: hello" "$(stderr_of log::info hello)"
}

function test_format_prints_on_stdout() {
  assert_equals "app: info: hi" "$(log::format info app "" hi)"
}

function test_a_replaced_format_printing_on_stdout_ends_on_stderr() {
  local out err
  out="$(
    # shellcheck disable=SC2329 # called by log::log
    log::format() { printf 'custom %s\n' "$4"; }
    log::info hi 2>/dev/null
  )"
  err="$(
    # shellcheck disable=SC2329 # called by log::log
    log::format() { printf 'custom %s\n' "$4"; }
    stderr_of log::info hi
  )"

  assert_empty "${out}"
  assert_equals "custom hi" "${err}"
}

function test_message_is_printed_as_given() {
  assert_equals 'app: info: a\tb\e[31m' "$(stderr_of log::info 'a\tb\e[31m')"
}

function test_log_line_has_no_escape_codes() {
  local out
  out="$(stderr_of log::error hello)"

  [[ "${out}" != *$'\e'* ]]
  assert_successful_code
}

function test_message_goes_to_stderr_only() {
  assert_empty "$(log::info hello 2>/dev/null)"
}

function test_default_channel_is_app() {
  assert_equals "app" "$(log::get_default_channel)"
}

function test_default_channel_is_trimmed() {
  log::set_default_channel $'\t web \t'

  assert_equals "web" "$(log::get_default_channel)"
}

# Rules are split on whitespace, so no rule could name such a channel.
function test_set_default_channel_rejects_whitespace_inside_the_name() {
  local status=0
  log::set_default_channel "my app" 2>/dev/null || status=$?

  assert_equals 1 "${status}"
  assert_equals "log: error: channel name 'my app' contains whitespace" \
    "$(stderr_of log::set_default_channel "my app")"
  assert_equals "app" "$(log::get_default_channel)"
}

function test_channel_rejects_whitespace_inside_the_name() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'log::channel "my web" || echo "rc=$?"\n' > "${dir}/web.sh"

  local output
  output="$(. "${dir}/web.sh" 2>&1)"

  assert_contains "log: error: channel name 'my web' contains whitespace" "${output}"
  assert_contains "rc=1" "${output}"
}

function provider_required_arguments() {
  bashunit::data_set "log::set_level" "level"
  bashunit::data_set "log::set_default_channel" "channel"
  bashunit::data_set "log::log" "level"
}

# A missing argument stops the shell with the parameter's name.
# @data_provider provider_required_arguments
function test_::1::_names_its_missing_::2::() {
  local output
  output="$(bash -c '. "$1"; "$2"' _ "${CORE}" "$1" 2>&1)"

  assert_contains "$2" "${output}"
}

# Strict mode sets IFS to newline and tab: `$*` would join with a newline.
function __log_test::with_strict_ifs() {
  env -i PATH="${PATH}" bash -c 'IFS="$2"; . "$1"; eval "$3"' _ "${CORE}" $'\n\t' "$1" 2>&1
}

function test_message_words_are_joined_with_spaces_whatever_ifs() {
  assert_equals "app: info: hello big world" \
    "$(__log_test::with_strict_ifs 'log::info hello "big world"')"
}

function test_channel_rules_apply_whatever_ifs() {
  assert_empty "$(__log_test::with_strict_ifs 'log::set_channels -web -db; LOG_CHANNEL=db log::info hidden')"
  assert_empty "$(__log_test::with_strict_ifs 'log::set_channels "-web -db"; LOG_CHANNEL=db log::info hidden')"
}

function test_set_channels_replaces_the_previous_rules() {
  log::set_channels -web
  log::set_channels -db

  assert_equals "web: info: hello" "$(stderr_of log_from_web_channel hello)"
}

function test_rules_may_be_given_as_several_arguments() {
  log::set_channels -web -db

  assert_empty "$(LOG_CHANNEL=db stderr_of log::info hidden)"
  assert_empty "$(stderr_of log_from_web_channel hidden)"
}

function test_local_log_channel_tags_the_message() {
  assert_equals "web: info: hello" "$(stderr_of log_from_web_channel hello)"
}

# The child lists the directory before exiting: a cleanup at exit would hide
# a file left behind.
function test_logging_writes_no_file() {
  local tmp; tmp="$(bashunit::temp_dir)"

  local listing
  listing="$(env -i PATH="${PATH}" TMPDIR="${tmp}" bash -c '
    . "$1"; LOG_CHANNEL=web log::info hello 2>/dev/null; ls -A "$TMPDIR"' _ "${CORE}")"

  assert_empty "${listing}"
}

function test_unknown_level_logs_an_error_and_returns_1() {
  assert_equals "log: error: unknown level 'foo'" "$(stderr_of log::log foo hi)"

  log::log foo hi 2>/dev/null
  assert_general_error
}

function test_unknown_level_does_not_kill_the_shell_under_set_u() {
  local output
  output="$(bash -c 'set -u; . "$1"; log::log foo hi 2>/dev/null; echo "status=$?"' _ "${CORE}")"

  assert_equals "status=1" "${output}"
}

function test_set_level_rejects_an_unknown_level() {
  log::set_level notice

  assert_equals "log: error: unknown level 'foo'" "$(stderr_of log::set_level foo)"
  log::set_level foo 2>/dev/null
  assert_general_error
  assert_equals "notice" "$(log::get_level)"
}

# Writes a module that registers its channel, then defines <name>::hello.
function make_module() {
  local dir="$1" name="$2"
  cat > "${dir}/${name}.sh" <<MODULE
log::channel ${name}
${name}::hello() { log::info "hello"; }
MODULE
}

function test_function_of_a_registered_file_logs_on_its_channel() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  . "${dir}/web.sh"

  assert_equals "web: info: hello" "$(stderr_of web::hello)"
}

function test_top_level_code_of_a_registered_file_logs_on_its_channel() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'log::channel web\nlog::info "loading"\n' > "${dir}/web.sh"

  assert_equals "web: info: loading" "$(stderr_of . "${dir}/web.sh")"
}

function test_file_channel_applies_in_a_subshell() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  . "${dir}/web.sh"

  assert_equals "web: info: hello" "$(stderr_of eval 'echo "$(web::hello)"')"
}

function test_function_keeps_its_file_channel_when_called_from_another_file() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  make_module "${dir}" db
  echo 'db::query() { web::hello; }' >> "${dir}/db.sh"
  . "${dir}/web.sh"
  . "${dir}/db.sh"

  assert_equals "web: info: hello" "$(stderr_of db::query)"
}

function test_two_files_keep_their_own_channels() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  make_module "${dir}" db
  . "${dir}/web.sh"
  . "${dir}/db.sh"

  assert_equals "web: info: hello"$'\n'"db: info: hello" \
    "$(stderr_of web::hello; stderr_of db::hello)"
}

function test_local_log_channel_overrides_the_file_channel() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  cat >> "${dir}/web.sh" <<'MODULE'
web::special() {
  # shellcheck disable=SC2034 # read by log::log
  local LOG_CHANNEL=special
  log::info "hello"
}
MODULE
  . "${dir}/web.sh"

  assert_equals "special: info: hello" "$(stderr_of web::special)"
}

function test_unregistered_file_uses_the_default_channel() {
  local dir; dir="$(bashunit::temp_dir)"
  echo 'plain::hello() { log::info "hello"; }' > "${dir}/plain.sh"
  . "${dir}/plain.sh"

  assert_equals "app: info: hello" "$(stderr_of plain::hello)"
}

function test_unregistered_file_inherits_its_callers_channel() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  echo 'web::call_plain() { plain::hello; }' >> "${dir}/web.sh"
  echo 'plain::hello() { log::info "hello"; }' > "${dir}/plain.sh"
  . "${dir}/web.sh"
  . "${dir}/plain.sh"

  assert_equals "web: info: hello" "$(stderr_of web::call_plain)"
}

function test_inherits_through_a_chain_of_unregistered_files() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  echo 'web::call_plain() { plain_a::hello; }' >> "${dir}/web.sh"
  echo 'plain_a::hello() { plain_b::hello; }' > "${dir}/plain_a.sh"
  echo 'plain_b::hello() { log::info "hello"; }' > "${dir}/plain_b.sh"
  . "${dir}/web.sh"
  . "${dir}/plain_a.sh"
  . "${dir}/plain_b.sh"

  assert_equals "web: info: hello" "$(stderr_of web::call_plain)"
}

function test_nearest_registered_caller_wins() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  make_module "${dir}" db
  echo 'web::call_db() { db::call_plain; }' >> "${dir}/web.sh"
  echo 'db::call_plain() { plain::hello; }' >> "${dir}/db.sh"
  echo 'plain::hello() { log::info "hello"; }' > "${dir}/plain.sh"
  . "${dir}/web.sh"
  . "${dir}/db.sh"
  . "${dir}/plain.sh"

  assert_equals "db: info: hello" "$(stderr_of web::call_db)"
}

function test_top_level_code_of_an_unregistered_file_inherits_from_the_requiring_file() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'log::channel web\nrequire ./plain\n' > "${dir}/web.sh"
  echo 'log::info "hello"' > "${dir}/plain.sh"

  assert_equals "web: info: hello" "$(stderr_of . "${dir}/web.sh")"
}

function test_channel_without_a_name_returns_1() {
  local status=0
  log::channel 2>/dev/null || status=$?

  assert_equals 1 "${status}"
  assert_equals "log: error: log::channel needs a channel name" "$(stderr_of log::channel)"
}

function test_channel_outside_a_file_returns_1() {
  local output
  output="$("${BASH}" -c '. "$1"; set +e; log::channel x; echo "rc=$?"' _ "${TEST_BOOTSTRAP}" 2>&1)"

  assert_contains "log::channel must be called from a file" "${output}"
  assert_contains "rc=1" "${output}"
}

function test_set_default_channel_rejects_a_blank_name() {
  local status=0
  log::set_default_channel "   " 2>/dev/null || status=$?

  assert_equals 1 "${status}"
  assert_equals "log: error: default channel name is blank" \
    "$(stderr_of log::set_default_channel "   ")"
  assert_equals "app" "$(log::get_default_channel)"
}

function test_a_blank_default_channel_does_not_stop_the_next_log_line() {
  local out
  out="$(bash -c '. "$1"; log::set_default_channel "   " 2>/dev/null; log::info hi; echo "status=$?"' _ "${CORE}" 2>&1)"

  assert_contains "app: info: hi" "${out}"
  assert_contains "status=0" "${out}"
}

function test_default_settings_in_a_fresh_shell() {
  local out
  out="$(bash -c '. "$1"; echo "level=$(log::get_level)"; echo "channel=$(log::get_default_channel)"' _ "${CORE}")"

  assert_contains "level=info" "${out}"
  assert_contains "channel=app" "${out}"
}

function provider_unknown_levels() {
  bashunit::data_set '$(touch x)'
  bashunit::data_set '@'
}

# @data_provider provider_unknown_levels
function test_the_unknown_level_::1::_runs_nothing() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"

  output="$(cd "${dir}" && stderr_of log::log "$1" hi)"
  (cd "${dir}" && log::log "$1" hi 2>/dev/null) || status=$?

  assert_equals 1 "${status}"
  assert_contains "unknown level" "${output}"
  assert_file_not_exists "${dir}/x"
}

# In a clean child, so other tests' channels don't shift the numbers: sources
# the files before `--`, evals each call after it, and prints log::format's
# arguments as level|channel|number|message.
function __log_test::format_args_in_child() {
  env -i PATH="${PATH}" bash -c '
    core="$1"; shift
    . "${core}"
    log::format() { printf "%s|%s|%s|%s\n" "$@"; }
    while [[ "$1" != -- ]]; do . "$1"; shift; done; shift
    for call in "$@"; do eval "${call}"; done' _ "${CORE}" "$@" 2>&1
}

function test_a_replaced_format_gets_level_channel_number_and_message() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web

  assert_equals "info|web|0|hello" \
    "$(__log_test::format_args_in_child "${dir}/web.sh" -- web::hello)"
}

function test_unregistered_channel_passes_an_empty_number() {
  assert_equals "info|db||hi" \
    "$(__log_test::format_args_in_child -- 'LOG_CHANNEL=db log::info hi')"
}

function test_registered_channels_get_numbers_in_registration_order() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" abc
  make_module "${dir}" bca
  make_module "${dir}" cab

  assert_equals "info|abc|0|hello"$'\n'"info|bca|1|hello"$'\n'"info|cab|2|hello" \
    "$(__log_test::format_args_in_child "${dir}/abc.sh" "${dir}/bca.sh" "${dir}/cab.sh" \
      -- abc::hello bca::hello cab::hello)"
}

# The number is assigned at registration, in the main shell, so a subshell
# inherits it.
function test_registered_channel_keeps_its_number_in_a_subshell() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" abc
  make_module "${dir}" bca

  assert_equals "info|bca|1|hello" \
    "$(__log_test::format_args_in_child "${dir}/abc.sh" "${dir}/bca.sh" \
      -- 'echo "$(bca::hello 2>&1)" >&2')"
}

function test_registering_a_channel_again_keeps_its_number() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  make_module "${dir}" db
  # A second file registering the same channel, after db took the next number.
  printf 'log::channel web\nagain::hello() { log::info "hello"; }\n' > "${dir}/again.sh"

  assert_equals "info|web|0|hello"$'\n'"info|db|1|hello"$'\n'"info|web|0|hello" \
    "$(__log_test::format_args_in_child "${dir}/web.sh" "${dir}/db.sh" "${dir}/again.sh" \
      -- web::hello db::hello again::hello)"
}

# The level check runs before anything else, so a hidden line costs no call.
function test_lines_below_the_level_never_reach_format() {
  local out
  out="$(env -i PATH="${PATH}" bash -c '
    . "$1"
    calls=0
    log::format() { calls=$((calls + 1)); }
    log::debug hidden
    echo "calls=${calls}"' _ "${CORE}" 2>&1)"

  assert_equals "calls=0" "${out}"
}

# The load guard returns at once, so the second source can't redefine
# log::format over a replacement.
function test_a_second_source_of_the_core_keeps_a_replaced_format() {
  local out
  out="$(env -i PATH="${PATH}" bash -c '
    . "$1"
    log::format() { printf "custom %s\n" "$4"; }
    . "$1"
    log::info hi' _ "${CORE}" 2>&1)"

  assert_equals "custom hi" "${out}"
}

# Channel rules

# Writes a file that never registers a channel, defining <name>::hello.
function make_plain() {
  local dir="$1" name="$2"
  echo "${name}::hello() { log::info \"hello\"; }" > "${dir}/${name}.sh"
}

# Appends to a module a <name>::call that calls <callee>::hello.
function make_caller() {
  local dir="$1" name="$2" callee="$3"
  echo "${name}::call() { ${callee}::hello; }" >> "${dir}/${name}.sh"
}

# The smoke test reads a literal `<name>::` as a namespace the file must
# require, so the tests call fixture functions through these.
function hello_of() { "${1}::hello"; }
function call_of() { "${1}::call"; }

# The rules, a channel, a level, and whether its lines show.
function provider_channel_rules() {
  bashunit::data_set "" "web" "info" "shown"
  bashunit::data_set "-web" "web" "info" "hidden"
  bashunit::data_set "-web" "db" "info" "shown"
  bashunit::data_set "-web -db" "db" "info" "hidden"
  bashunit::data_set "-web +web" "web" "info" "shown"
  bashunit::data_set "+web -web" "web" "info" "hidden"
  bashunit::data_set "-*" "web" "info" "hidden"
  bashunit::data_set "-* +web" "web" "info" "shown"
  bashunit::data_set "-* web" "web" "info" "shown"
  bashunit::data_set "-app" "app" "warning" "hidden"
  bashunit::data_set "-app" "app" "error" "shown"
  bashunit::data_set "-*" "app" "error" "shown"
}

# @data_provider provider_channel_rules
function test_with_rules_::1::_::2::_::3::_lines_are_::4::() {
  log::set_channels "$1"

  local line
  line="$(LOG_CHANNEL="$2" stderr_of "log::$3" hello)"

  if [[ "$4" == shown ]]; then
    assert_equals "$2: $3: hello" "${line}"
  else
    assert_empty "${line}"
  fi
}

function test_every_channel_is_enabled_by_default() {
  local web=0 require=0
  log::is_channel_enabled web || web=$?
  log::is_channel_enabled require || require=$?

  assert_equals 0 "${web}"
  assert_equals 0 "${require}"
  assert_equals "require: info: hello" "$(LOG_CHANNEL=require stderr_of log::info hello)"
}

function test_log_channels_env_is_ignored() {
  log::set_channels "+web"
  # shellcheck disable=SC2034 # must not be read by the core
  LOG_CHANNELS="-web"

  assert_equals "web: info: hello" "$(stderr_of log_from_web_channel hello)"
}

function test_is_channel_enabled_does_not_leak_variables() {
  unset parts i

  log::is_channel_enabled web

  [[ -v parts ]]
  assert_general_error
  [[ -v i ]]
  assert_general_error
}

function test_unregistered_file_follows_its_callers_channel_rules() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  make_caller "${dir}" web plain
  make_plain "${dir}" plain
  . "${dir}/web.sh"
  . "${dir}/plain.sh"
  log::set_channels "-web"

  assert_empty "$(stderr_of call_of web)"
}

function test_file_channel_follows_channel_rules() {
  local dir; dir="$(bashunit::temp_dir)"
  make_module "${dir}" web
  . "${dir}/web.sh"
  log::set_channels "-web"

  assert_empty "$(stderr_of hello_of web)"
}

# A muted line returns 0, and a script under `set -e` stops on 1.
function test_a_muted_line_does_not_stop_a_set_e_script() {
  local out
  out="$("${BASH}" -c '. "$1"; log::set_channels "-app"; log::info x; echo after' _ "${TEST_BOOTSTRAP}" 2>&1)"

  assert_equals "after" "${out}"
}

# The rules run before log::format, so a replacement can't forget them.
function test_a_muted_line_never_reaches_format() {
  local out
  out="$(env -i PATH="${PATH}" bash -c '
    . "$1"
    calls=0
    log::format() { calls=$((calls + 1)); }
    log::set_channels "-web"
    LOG_CHANNEL=web log::info hidden
    echo "after info: ${calls}"
    LOG_CHANNEL=web log::error shown
    echo "after error: ${calls}"' _ "${CORE}" 2>&1)"

  assert_equals "after info: 0"$'\n'"after error: 1" "${out}"
}
