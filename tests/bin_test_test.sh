#!/usr/bin/env bash

# shellcheck disable=SC2016 # fixtures hold literal shell code

BIN_TEST="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/test"

# The fixtures are generated at run time: committed failing test files would be
# discovered by the real suite.
function write_fixture() {
  local file="${1}" result="${2}"

  printf 'function test_fixture() {\n  %s\n}\n' "${result}" > "${file}"
}

# Prints bin/test's exit code, whatever its output.
function exit_code_of_bin_test() {
  "${BIN_TEST}" "$@" >/dev/null 2>&1 && echo 0 || echo $?
}

function test_exits_0_when_all_tests_pass() {
  local dir; dir="$(bashunit::temp_dir)"
  write_fixture "${dir}/pass_test.sh" "assert_equals 1 1"

  assert_equals 0 "$(exit_code_of_bin_test "${dir}")"
}

function test_exits_non_zero_when_a_test_fails() {
  local dir; dir="$(bashunit::temp_dir)"
  write_fixture "${dir}/fail_test.sh" "assert_equals 1 2"

  assert_equals 1 "$(exit_code_of_bin_test "${dir}")"
}

function test_runs_only_the_given_paths() {
  local dir; dir="$(bashunit::temp_dir)"
  mkdir "${dir}/given" "${dir}/other"
  write_fixture "${dir}/given/pass_test.sh" "assert_equals 1 1"
  write_fixture "${dir}/other/fail_test.sh" "assert_equals 1 2"

  assert_equals 0 "$(exit_code_of_bin_test "${dir}/given")"
}

function test_compares_snapshots_when_given_an_absolute_path() {
  local root; root="$(cd "$(dirname "${BIN_TEST}")/.." && pwd)"
  local output code=0

  output="$("${BIN_TEST}" "${root}/tests/fixtures/bin_test/snapshot_fixture.sh" 2>&1)" || code=$?

  assert_equals 0 "${code}"
  assert_not_contains "snapshots created" "${output}"
  # An absolute path that reaches bashunit unconverted gets its snapshot
  # written under "<repo>/<absolute path>". Checking the directory, not the
  # output, catches it on every run: the stray file passes from the second one.
  assert_directory_not_exists "${root}/${root#/}"
}

function test_resolves_relative_paths_against_the_caller_directory() {
  local root; root="$(cd "$(dirname "${BIN_TEST}")/.." && pwd)"

  assert_equals 0 "$(cd "${root}/tests" && exit_code_of_bin_test smoke_test.sh)"
}

# macOS ships a BSD userland: its realpath has no --relative-to.
function test_does_not_need_gnu_realpath() {
  local root; root="$(cd "$(dirname "${BIN_TEST}")/.." && pwd)"
  local fake_bin; fake_bin="$(bashunit::temp_dir)"
  printf '#!/bin/sh\necho "realpath: illegal option" >&2\nexit 1\n' > "${fake_bin}/realpath"
  chmod +x "${fake_bin}/realpath"

  assert_equals 0 "$(cd "${root}/tests" && PATH="${fake_bin}:${PATH}" exit_code_of_bin_test smoke_test.sh)"
}

function test_runs_a_package_by_name() {
  local output

  output="$("${BIN_TEST}" fancy-logger 2>&1)"

  assert_contains "Colors on uses the bracketed look" "${output}"
  assert_not_contains "Sourcing twice keeps loaded files" "${output}"
}

function test_runs_core_by_name() {
  local output

  output="$("${BIN_TEST}" core 2>&1)"

  assert_contains "Sourcing twice keeps loaded files" "${output}"
  assert_not_contains "Colors on uses the bracketed look" "${output}"
}

# The untagged fixture fails, so the exit code tells which files ran.
function provider_tag_options() {
  bashunit::data_set "--tag integration" 0
  bashunit::data_set "--exclude-tag integration" 1
}

# @data_provider provider_tag_options
function test_::1::_exits_::2::_when_only_the_tagged_file_passes() {
  local dir; dir="$(bashunit::temp_dir)"
  write_fixture "${dir}/unit_test.sh" "assert_equals 1 2"
  write_fixture "${dir}/tagged_test.sh" "assert_equals 1 1"
  printf '# @tags integration\n%s\n' "$(cat "${dir}/tagged_test.sh")" > "${dir}/tagged_test.sh"

  local -a options
  read -ra options <<< "$1"

  assert_equals "$2" "$(exit_code_of_bin_test "${options[@]}" "${dir}")"
}

function provider_wrong_options() {
  bashunit::data_set "--tag" "--tag needs a tag"
  bashunit::data_set "--fast" "unknown option: --fast"
}

# @data_provider provider_wrong_options
function test_the_wrong_option_::1::_is_a_usage_error() {
  local output code=0

  output="$("${BIN_TEST}" "$1" 2>&1)" || code=$?

  assert_equals 2 "${code}"
  assert_contains "$2" "${output}"
}

# The fixture is a test file: it runs inside bin/test's cleaned environment.
function test_hides_the_callers_environment_from_tests() {
  local dir; dir="$(bashunit::temp_dir)"
  write_fixture "${dir}/env_test.sh" \
    '[[ ! -v CAIRN_TEST_CANARY ]] || return 1'

  local code=0
  CAIRN_TEST_CANARY=leak "${BIN_TEST}" "${dir}" \
    >/dev/null 2>&1 || code=$?

  assert_equals 0 "${code}"
}

function test_keeps_path_and_home_for_tests() {
  local dir; dir="$(bashunit::temp_dir)"
  write_fixture "${dir}/kept_test.sh" \
    '[[ -n "${HOME:-}" ]] && command -v shellcheck >/dev/null || return 1'

  assert_equals 0 "$(exit_code_of_bin_test "${dir}")"
}

function test_does_not_pass_an_unset_term() {
  local dir; dir="$(bashunit::temp_dir)"
  # Bash sets TERM=dumb itself when it starts without one: an empty TERM would
  # show that bin/test passed the unset variable along as an empty one.
  write_fixture "${dir}/term_test.sh" '[[ -n "${TERM:-}" ]] || return 1'

  local code=0
  env -u TERM "${BIN_TEST}" "${dir}" >/dev/null 2>&1 || code=$?

  assert_equals 0 "${code}"
}

function test_drops_the_trailing_slash_of_tmpdir() {
  local dir; dir="$(bashunit::temp_dir)"
  write_fixture "${dir}/tmpdir_test.sh" "assert_equals '${dir}' \"\${TMPDIR}\""

  assert_equals 0 "$(TMPDIR="${dir}/" exit_code_of_bin_test "${dir}")"
}

function test_resolves_a_symlinked_tmpdir() {
  local dir; dir="$(bashunit::temp_dir)"
  mkdir "${dir}/real" "${dir}/suite"
  ln -s "${dir}/real" "${dir}/link"
  write_fixture "${dir}/suite/tmpdir_test.sh" "assert_equals '${dir}/real' \"\${TMPDIR}\""

  assert_equals 0 "$(TMPDIR="${dir}/link" exit_code_of_bin_test "${dir}/suite")"
}

# A fake `mise` on PATH, printing the directory of a fake tool.
function fake_mise_with_tool() {
  local dir="${1}" mise_body="${2}"

  mkdir -p "${dir}/bin" "${dir}/tools"
  printf '#!/usr/bin/env bash\n%s\n' "${mise_body}" > "${dir}/bin/mise"
  printf '#!/usr/bin/env bash\n' > "${dir}/tools/faketool"
  chmod +x "${dir}/bin/mise" "${dir}/tools/faketool"
}

function test_puts_mise_tool_directories_first_on_path() {
  local dir; dir="$(bashunit::temp_dir)"
  fake_mise_with_tool "${dir}" 'echo "$(dirname "${BASH_SOURCE[0]}")/../tools"'
  mkdir "${dir}/fixture"
  write_fixture "${dir}/fixture/path_test.sh" \
    "[[ \"\$(command -v faketool)\" == '${dir}/bin/../tools/faketool' ]] || return 1"

  local code=0
  PATH="${dir}/bin:${PATH}" "${BIN_TEST}" "${dir}/fixture" >/dev/null 2>&1 \
    || code=$?

  assert_equals 0 "${code}"
}

function test_keeps_the_plain_path_when_mise_fails() {
  local dir; dir="$(bashunit::temp_dir)"
  fake_mise_with_tool "${dir}" 'echo "$(dirname "${BASH_SOURCE[0]}")/../tools"; exit 1'
  mkdir "${dir}/fixture"
  write_fixture "${dir}/fixture/path_test.sh" \
    '! command -v faketool >/dev/null && command -v shellcheck >/dev/null || return 1'

  local code=0
  PATH="${dir}/bin:${PATH}" "${BIN_TEST}" "${dir}/fixture" >/dev/null 2>&1 \
    || code=$?

  assert_equals 0 "${code}"
}

# A PATH with only what bin/test itself needs, so no pinned tool is found.
function test_says_to_run_mise_install_when_bashunit_is_missing() {
  local dir; dir="$(bashunit::temp_dir)"
  mkdir "${dir}/fixture" "${dir}/bin"
  write_fixture "${dir}/fixture/pass_test.sh" "assert_equals 1 1"
  local tool
  for tool in bash env dirname; do
    ln -s "$(command -v "${tool}")" "${dir}/bin/${tool}"
  done

  local code=0 stderr
  stderr="$(PATH="${dir}/bin" "${dir}/bin/bash" "${BIN_TEST}" "${dir}/fixture" 2>&1 >/dev/null)" \
    || code=$?

  assert_equals 1 "${code}"
  assert_contains "mise install" "${stderr}"
}
