#!/usr/bin/env bash

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

# Tests that look commands up run in a subshell whose PATH holds only the fake
# executables they create, so no host binary can answer.
function __cairn_require_bin_test::fake_bin_dir() {
  local dir name
  dir="$(bashunit::temp_dir)"
  for name in "$@"; do
    printf '#!/bin/sh\n' > "${dir}/${name}"
    chmod +x "${dir}/${name}"
  done
  printf '%s' "${dir}"
}

function test_succeeds_when_the_command_exists() {
  local dir output status=0
  dir="$(__cairn_require_bin_test::fake_bin_dir present)"

  output="$(PATH="${dir}"; cairn::require_bin present 2>&1)" || status=$?

  assert_equals 0 "${status}"
  assert_empty "${output}"
}

function test_accepts_a_function_as_a_command() {
  local dir output status=0
  dir="$(__cairn_require_bin_test::fake_bin_dir)"

  # shellcheck disable=SC2329 # only found through `command -v`
  output="$(PATH="${dir}"; mocked_cmd() { :; }; cairn::require_bin mocked_cmd 2>&1)" || status=$?

  assert_equals 0 "${status}"
  assert_empty "${output}"
}

function test_exits_when_a_command_is_missing() {
  local dir output status=0
  dir="$(__cairn_require_bin_test::fake_bin_dir)"

  output="$( (PATH="${dir}"; cairn::require_bin missing_cmd; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "missing required command: missing_cmd" "${output}"
  assert_not_contains "after" "${output}"
}

# Both commands exist, so only the count can fail.
function test_exits_with_more_than_one_command() {
  local dir output status=0
  dir="$(__cairn_require_bin_test::fake_bin_dir present_a present_b)"

  output="$( (PATH="${dir}"; cairn::require_bin present_a present_b; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "cairn::require_bin takes one command, got 2" "${output}"
  assert_not_contains "after" "${output}"
}

function test_exits_without_a_command() {
  local output status=0

  output="$( (cairn::require_bin; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "cairn::require_bin takes one command, got 0" "${output}"
  assert_not_contains "after" "${output}"
}

# Loads the module in a child shell whose PATH is the given one.
function __cairn_require_bin_test::load_with_path() {
  local path="$1" module="$2"
  # shellcheck disable=SC2016 # expanded by the child shell, not this one
  env PATH="${path}" "${BASH}" -c '. "$1"; require "$2"' _ "${CORE}" "${module}" 2>&1
}

# The form every package copies for a flavor check: the block runs only when
# the command exists, because cairn::require_bin exits otherwise.
function test_a_flavor_block_runs_only_when_the_command_exists() {
  local with without module out status=0
  with="$(__cairn_require_bin_test::fake_bin_dir fake)"
  without="$(__cairn_require_bin_test::fake_bin_dir)"
  module="$(bashunit::temp_dir)/mod.sh"
  printf '%s\n' 'cairn::require_bin fake && { echo checked; }' 'echo loaded' > "${module}"

  out="$(__cairn_require_bin_test::load_with_path "${with}" "${module}")"
  assert_contains "checked" "${out}"
  assert_contains "loaded" "${out}"

  out="$(__cairn_require_bin_test::load_with_path "${without}" "${module}")" || status=$?
  assert_equals 1 "${status}"
  assert_contains "missing required command: fake" "${out}"
  assert_not_contains "checked" "${out}"
}
