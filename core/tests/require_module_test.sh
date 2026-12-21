#!/usr/bin/env bash
# shellcheck disable=SC2016 # fixture modules and child scripts expand their own variables
# shellcheck disable=SC1091 # fixture files are sourced from paths known at run time

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

# Fixture modules record what was sourced, and in which order, in this array.
function set_up() {
  REQUIRE_TEST_ORDER=()
  TMP="$(bashunit::temp_dir)"
  PKGS="${TMP}/pkgs"
  mkdir -p "${PKGS}"
  require::add_path "${PKGS}"
}

function __require_module_test::write() {
  local file="$1"; shift
  mkdir -p "${file%/*}"
  printf '%s\n' "$@" > "${file}"
}

# A file that records its name, then runs the given lines.
function __require_module_test::make_file() {
  local file="$1" name="$2"; shift 2
  __require_module_test::write "${file}" "REQUIRE_TEST_ORDER+=(\"${name}\")" "$@"
}

function __require_module_test::make_package() {
  local name="$1"; shift
  __require_module_test::make_file "${PKGS}/${name}/index.sh" "${name}" "$@"
}

function __require_module_test::order() {
  echo "${REQUIRE_TEST_ORDER[*]}"
}

function test_loads_a_package_by_name() {
  __require_module_test::make_package a

  require a

  assert_equals "a" "$(__require_module_test::order)"
}

function test_require_module_is_the_same_loader() {
  __require_module_test::make_package a

  require::module a
  require a

  assert_equals "a" "$(__require_module_test::order)"
}

function test_loads_a_file_relative_to_the_calling_file() {
  __require_module_test::write "${TMP}/app/main.sh" 'require ./lib'
  __require_module_test::make_file "${TMP}/app/lib.sh" lib

  cd "${TMP}" || return
  . "${TMP}/app/main.sh"

  assert_equals "lib" "$(__require_module_test::order)"
}

function test_relative_to_the_file_holding_the_call_inside_a_function() {
  __require_module_test::write "${TMP}/app/main.sh" 'load() { require ./lib; }'
  __require_module_test::make_file "${TMP}/app/lib.sh" lib

  . "${TMP}/app/main.sh"
  cd "${TMP}" || return
  load

  assert_equals "lib" "$(__require_module_test::order)"
}

function test_loads_a_file_from_a_parent_directory() {
  __require_module_test::write "${TMP}/app/main.sh" 'require ../shared/util'
  __require_module_test::make_file "${TMP}/shared/util.sh" util

  . "${TMP}/app/main.sh"

  assert_equals "util" "$(__require_module_test::order)"
}

# A path is normalized, so two spellings of one file load it once.
function test_dot_segments_name_the_same_file() {
  __require_module_test::write "${TMP}/app/main.sh" 'require ./sub/../lib' 'require ./lib' 'require ./././lib'
  __require_module_test::make_file "${TMP}/app/lib.sh" lib
  mkdir -p "${TMP}/app/sub"

  . "${TMP}/app/main.sh"

  assert_equals "lib" "$(__require_module_test::order)"
}

# Logged with the path as the caller can read it, segments resolved.
function test_a_missing_file_is_reported_with_its_normalized_path() {
  __require_module_test::write "${TMP}/app/main.sh" 'require ./sub/../nope'

  local output status=0
  output="$( (. "${TMP}/app/main.sh"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "file '${TMP}/app/nope.sh' not found" "${output}"
  assert_not_contains "after" "${output}"
}

function test_accepts_the_sh_extension() {
  __require_module_test::write "${TMP}/app/main.sh" 'require ./lib.sh'
  __require_module_test::make_file "${TMP}/app/lib.sh" lib

  . "${TMP}/app/main.sh"

  assert_equals "lib" "$(__require_module_test::order)"
}

function test_loads_an_absolute_path() {
  __require_module_test::make_file "${TMP}/shared/util.sh" util

  require "${TMP}/shared/util"

  assert_equals "util" "$(__require_module_test::order)"
}

function test_resolves_against_the_current_directory_without_a_calling_file() {
  __require_module_test::make_file "${TMP}/cwd/lib.sh" lib

  local output
  output="$(env -i PATH="${PATH}" bash -c '
    . "$1"; cd "$2"; require ./lib; echo "${REQUIRE_TEST_ORDER[*]}"' _ "${CORE}" "${TMP}/cwd" 2>&1)"

  assert_equals "lib" "${output}"
}

# The entry script's BASH_SOURCE stays relative to where it started, so a cd
# before its require lines must not change what it resolves against.
function test_resolves_a_relative_entry_script_after_a_cd() {
  __require_module_test::write "${TMP}/app/bin/tool" \
    '. "$1"; cd "$2"; require ../lib/net; echo "${REQUIRE_TEST_ORDER[*]}"'
  __require_module_test::make_file "${TMP}/app/lib/net.sh" net
  mkdir -p "${TMP}/other"

  local output
  output="$(cd "${TMP}/app" && env -i PATH="${PATH}" bash bin/tool "${CORE}" "${TMP}/other" 2>&1)"

  assert_equals "net" "${output}"
}

# A cd before the core loads moves the directory the entry script's relative
# path means something from: the core can't recover it, so it says so rather
# than load whatever the path reaches from the new directory.
function test_a_cd_before_sourcing_the_core_is_reported() {
  __require_module_test::write "${TMP}/app/bin/tool" \
    'cd "$2"; . "$1"; require ../lib/net; echo "after ${REQUIRE_TEST_ORDER[*]}"'
  __require_module_test::make_file "${TMP}/app/lib/net.sh" net
  # What the path reaches from the new directory.
  mkdir -p "${TMP}/other/bin"
  __require_module_test::make_file "${TMP}/other/lib/net.sh" wrong

  local output status=0
  output="$(cd "${TMP}/app" && env -i PATH="${PATH}" bash bin/tool "${CORE}" "${TMP}/other" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "source the core before any cd" "${output}"
  assert_not_contains "after" "${output}"
}

function test_a_package_loads_another_file_of_its_own() {
  __require_module_test::make_package a 'require ./src/helpers'
  __require_module_test::make_file "${PKGS}/a/src/helpers.sh" helpers

  require a

  assert_equals "a helpers" "$(__require_module_test::order)"
}

function test_a_file_inside_a_package_is_not_found_by_its_short_name() {
  __require_module_test::make_package a
  __require_module_test::make_file "${PKGS}/a/src/b.sh" b

  local output status=0
  require a
  output="$( (require b) 2>&1)" || status=$?

  assert_equals "a" "$(__require_module_test::order)"
  assert_equals 1 "${status}"
  assert_contains "'b' not found in" "${output}"
}

function test_exits_with_more_than_one_target() {
  __require_module_test::make_package a 'echo "loaded a"'
  __require_module_test::make_package b 'echo "loaded b"'

  local output status=0
  output="$( (require a b; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "require takes one package name or file path, got 2" "${output}"
  assert_not_contains "loaded" "${output}"
  assert_not_contains "after" "${output}"
}

# `.` would pass the caller's arguments on: a module reading $1 at its top
# must see its own defaults.
function test_a_module_sees_no_positional_parameters() {
  __require_module_test::make_package a 'REQUIRE_TEST_ARGC=$#'

  require a

  assert_equals "0" "${REQUIRE_TEST_ARGC}"
}

# Packages find their own files from BASH_SOURCE, so it has to be absolute
# even when the search path was added as a relative folder.
function test_a_module_function_sees_its_file_as_an_absolute_path() {
  __require_module_test::write "${TMP}/rel/a/index.sh" 'a::here() { printf "%s\n" "${BASH_SOURCE[0]}"; }'

  __require_module_test::write "${TMP}/rel/main.sh" 'require::add_path .'

  . "${TMP}/rel/main.sh"
  require a

  assert_equals "${TMP}/rel/a/index.sh" "$(a::here)"
}

function test_sources_a_file_once() {
  __require_module_test::make_package a

  require a
  require a

  assert_equals "a" "$(__require_module_test::order)"
}

function test_same_file_by_name_and_by_path_loads_once() {
  __require_module_test::make_package a

  require a
  require "${PKGS}/a/index.sh"

  assert_equals "a" "$(__require_module_test::order)"
}

function test_a_cycle_loads_each_file_once() {
  __require_module_test::make_package a 'require b' 'a_loaded() { :; }'
  __require_module_test::make_package b 'require a' 'b_loaded() { :; }'

  local status=0
  require a || status=$?

  assert_equals 0 "${status}"
  assert_equals "a b" "$(__require_module_test::order)"
  assert_equals "function" "$(type -t a_loaded)"
  assert_equals "function" "$(type -t b_loaded)"
}

function test_a_shared_dependency_loads_once() {
  __require_module_test::make_package a 'require b' 'require c'
  __require_module_test::make_package b 'require d'
  __require_module_test::make_package c 'require d'
  __require_module_test::make_package d

  require a

  assert_equals "a b d c" "$(__require_module_test::order)"
}

function test_exits_for_an_unknown_package() {
  local output status=0

  output="$( (require nope; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "'nope' not found in" "${output}"
  assert_not_contains "after" "${output}"
}

function test_exits_for_a_missing_file() {
  local output status=0

  output="$( (require "${TMP}/nope"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "file '${TMP}/nope.sh' not found" "${output}"
  assert_not_contains "after" "${output}"
}

function test_exits_when_a_file_fails_to_load() {
  __require_module_test::make_package a 'return 1'

  local output status=0
  output="$( (require a; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "failed to load '${PKGS}/a/index.sh'" "${output}"
  assert_not_contains "after" "${output}"
}

# `.` returns the status of the file's last command, and bash can't tell it
# from an explicit `return 1`: both fail the load.
function test_a_failing_last_command_fails_the_load() {
  __require_module_test::make_package a 'REQUIRE_TEST_X=1' '[[ -z "${REQUIRE_TEST_X}" ]] && REQUIRE_TEST_X=default'

  local output status=0
  output="$( (require a; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "failed to load '${PKGS}/a/index.sh'" "${output}"
  assert_not_contains "after" "${output}"
}

function test_a_failing_dependency_stops_the_outer_require() {
  __require_module_test::make_package a 'require b' 'echo "a after b"'
  __require_module_test::make_package b 'return 1'

  local output status=0
  output="$( (require a) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_not_contains "a after b" "${output}"
}

function test_a_missing_command_in_a_module_stops_the_script() {
  __require_module_test::make_package a 'require::bin missing_cmd'

  local empty output status=0
  empty="$(bashunit::temp_dir)"
  output="$( (PATH="${empty}"; require a; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "missing required command: missing_cmd" "${output}"
  assert_not_contains "after" "${output}"
}

function test_exits_without_arguments() {
  local output status=0

  output="$( (require; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "require takes one package name or file path, got 0" "${output}"
  assert_not_contains "after" "${output}"
}

# Runs a child shell that sources the core, then the given script, and
# prints its output, then its exit status as a last "status:<n>" line (the
# callers run it in a command substitution, so a variable would be lost).
function __require_module_test::child() {
  local status=0
  bash -c '. "$1"; require::add_path "$2"; eval "$3"' _ "${CORE}" "${PKGS}" "$1" 2>&1 || status=$?
  echo "status:${status}"
}

function test_reports_a_failed_load_under_errexit() {
  __require_module_test::make_package a 'echo "a says no"' 'return 1'

  local out
  out="$(__require_module_test::child 'set -e; require a; echo after')"

  assert_contains "status:1" "${out}"
  assert_contains "a says no" "${out}"
  assert_contains "failed to load '${PKGS}/a/index.sh'" "${out}"
  assert_not_contains "after" "${out}"
}

function provider_errexit_modes() {
  bashunit::data_set "set -e"
  bashunit::data_set "set +e"
}

# @data_provider provider_errexit_modes
function test_a_failing_top_level_command_loads_on_under_::1::() {
  __require_module_test::make_package half 'false' 'echo "after false"'

  local out
  out="$(__require_module_test::child "$1; require half; echo loaded")"

  assert_contains "status:0" "${out}"
  assert_contains "after false" "${out}"
  assert_contains "loaded" "${out}"
  assert_not_contains "pop_var_context" "${out}"
}

function test_a_module_cannot_change_the_caller_options() {
  __require_module_test::make_package a 'set -euo pipefail'

  local out
  out="$(__require_module_test::child 'echo "before $- $(set -o | grep pipefail)"; require a; echo "after $- $(set -o | grep pipefail)"')"

  local before after
  before="$(grep '^before' <<< "${out}")"
  after="$(grep '^after' <<< "${out}")"
  assert_equals "before ${before#before }" "before ${after#after }"
}

function test_a_module_cannot_turn_off_the_caller_errexit() {
  __require_module_test::make_package a 'set +e'

  local out
  out="$(__require_module_test::child 'set -e; require a; echo "flags:$-"')"

  assert_contains "flags:" "${out}"
  assert_matches "flags:[a-zA-Z]*e" "${out}"
}

function test_options_set_after_require_are_kept() {
  __require_module_test::make_package a

  local out
  out="$(__require_module_test::child 'require a; set -u; echo "flags:$-"')"

  assert_matches "flags:[a-zA-Z]*u" "${out}"
}

function test_a_nested_load_restores_options_for_its_caller() {
  __require_module_test::make_package a 'require b' 'echo "a-flags:$-"'
  __require_module_test::make_package b 'set -u'

  local out
  out="$(__require_module_test::child 'require a; echo "flags:$-"')"

  assert_matches "a-flags:[a-zA-Z]*" "${out}"
  assert_not_matches "a-flags:[a-zA-Z]*u" "${out}"
  # grep splits the lines: a bash regex "^" would anchor to the whole output.
  assert_not_matches "flags:[a-zA-Z]*u" "$(grep '^flags:' <<< "${out}")"
}

function test_a_failing_nested_load_stops_the_script_under_errexit() {
  __require_module_test::make_package a 'require b' 'echo "a after b"'
  __require_module_test::make_package b 'return 1'

  local out
  out="$(__require_module_test::child 'set -e; require a; echo after')"

  assert_contains "status:1" "${out}"
  assert_contains "failed to load '${PKGS}/b/index.sh'" "${out}"
  assert_not_contains "a after b" "${out}"
}

function test_module_globals_survive_loading() {
  __require_module_test::make_package a 'REQUIRE_TEST_PLAIN=x' 'declare -gA REQUIRE_TEST_MAP=([k]=v)'

  require a

  assert_equals "x" "${REQUIRE_TEST_PLAIN}"
  assert_equals "v" "${REQUIRE_TEST_MAP[k]}"
}

function test_logs_each_loaded_file_at_debug_level() {
  __require_module_test::make_package a 'require ./src/helpers'
  __require_module_test::make_file "${PKGS}/a/src/helpers.sh" helpers

  log::set_level debug
  local output
  output="$(require a 2>&1)"

  assert_contains "loaded '${PKGS}/a/src/helpers.sh'" "${output}"
  assert_contains "loaded '${PKGS}/a/index.sh'" "${output}"
}

function test_loads_a_file_of_a_package() {
  __require_module_test::make_package a
  __require_module_test::make_file "${PKGS}/a/tests/assertions.sh" assertions

  require a/tests/assertions

  assert_equals "assertions" "$(__require_module_test::order)"
}

function test_a_package_file_accepts_the_sh_extension() {
  __require_module_test::make_package a
  __require_module_test::make_file "${PKGS}/a/tests/assertions.sh" assertions

  require a/tests/assertions.sh

  assert_equals "assertions" "$(__require_module_test::order)"
}

function test_a_package_file_and_its_path_load_once() {
  __require_module_test::make_package a
  __require_module_test::make_file "${PKGS}/a/tests/assertions.sh" assertions

  require a/tests/assertions
  require "${PKGS}/a/tests/assertions"

  assert_equals "assertions" "$(__require_module_test::order)"
}

function test_a_package_file_and_the_package_load_once() {
  __require_module_test::make_package a

  require a/index
  require a

  assert_equals "a" "$(__require_module_test::order)"
}

function test_exits_for_a_package_file_of_an_unknown_package() {
  local output status=0

  output="$( (require nope/tests/x; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "'nope/tests/x' not found in" "${output}"
  assert_not_contains "after" "${output}"
}

function test_exits_for_a_missing_file_in_a_package() {
  __require_module_test::make_package a

  local output status=0
  output="$( (require a/tests/nope; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "'a/tests/nope' not found in" "${output}"
  assert_not_contains "after" "${output}"
}

function test_exits_for_a_package_file_outside_the_package() {
  __require_module_test::make_package a
  __require_module_test::make_package b

  local output status=0
  output="$( (require a/../b/index; echo after; echo "${REQUIRE_TEST_ORDER[*]}") 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "must name a file inside package 'a'" "${output}"
  assert_not_contains "after" "${output}"
  assert_equals "" "$(__require_module_test::order)"
}

function test_exits_for_a_package_file_without_a_path() {
  __require_module_test::make_package a

  local output status=0
  output="$( (require a/; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "must name a file inside package 'a'" "${output}"
  assert_not_contains "after" "${output}"
}

function test_loads_a_one_file_module_by_name() {
  __require_module_test::make_file "${PKGS}/strings.sh" strings

  require strings

  assert_equals "strings" "$(__require_module_test::order)"
}

function test_a_one_file_module_by_name_and_by_path_loads_once() {
  __require_module_test::make_file "${PKGS}/strings.sh" strings

  require strings
  require "${PKGS}/strings.sh"

  assert_equals "strings" "$(__require_module_test::order)"
}

function test_exits_when_a_name_is_ambiguous() {
  __require_module_test::make_file "${PKGS}/a.sh" a-file
  __require_module_test::make_package a

  local output status=0
  output="$( (require a; echo after; echo "${REQUIRE_TEST_ORDER[*]}") 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "is ambiguous" "${output}"
  assert_not_contains "after" "${output}"
  assert_equals "" "$(__require_module_test::order)"
}

function test_loads_a_nested_module_by_name() {
  __require_module_test::make_file "${PKGS}/a/sub/index.sh" sub

  require a/sub

  assert_equals "sub" "$(__require_module_test::order)"
}

function provider_empty_or_dot_segments() {
  bashunit::data_set "a//x"
  bashunit::data_set "a/./x"
}

# @data_provider provider_empty_or_dot_segments
function test_exits_for_the_segments_of_::1::() {
  __require_module_test::make_package a
  __require_module_test::make_file "${PKGS}/a/x.sh" x

  local output status=0
  output="$( (require "$1"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "must name a file inside package 'a'" "${output}"
  assert_not_contains "after" "${output}"
  assert_equals "" "$(__require_module_test::order)"
}

# lib/cairn.sh matches the one-file rule: only the reserved check stops a
# silent re-source of the core.
function test_require_cairn_exits_even_with_a_cairn_sh_on_the_search_path() {
  __require_module_test::make_file "${PKGS}/cairn.sh" cairn

  local output status=0
  output="$( (require cairn; echo after; echo "${REQUIRE_TEST_ORDER[*]}") 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "package name 'cairn' is reserved by the core" "${output}"
  assert_not_contains "after" "${output}"
  assert_equals "" "$(__require_module_test::order)"
}

# One lookup rule: the first search path holding the file wins, even when an
# earlier path holds the package without that file.
function test_a_name_finds_the_first_path_holding_the_file() {
  local second="${TMP}/second"
  mkdir -p "${second}"
  require::add_path "${second}"
  __require_module_test::make_package a
  __require_module_test::make_file "${second}/a/tests/x.sh" second-x

  require a/tests/x

  assert_equals "second-x" "$(__require_module_test::order)"
}
