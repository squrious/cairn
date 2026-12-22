#!/usr/bin/env bash
# shellcheck disable=SC2016 # the child shells expand the single-quoted scripts
# The core executed as a command, and every way of sourcing it that must only
# define its functions.

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

function set_up() {
  TMP="$(bashunit::temp_dir)"
}

# Runs a command in a folder without packages, with a clean environment.
function __cairn_run_test::clean() {
  (cd "${TMP}" && env -i PATH="${PATH}" "$@" 2>&1)
}

function test_help_prints_the_usage() {
  local output status=0
  output="$(__cairn_run_test::clean "${BASH}" "${CORE}" --help)" || status=$?

  assert_equals 0 "${status}"
  assert_contains "usage: cairn.sh install" "${output}"
}

function provider_wrong_usages() {
  bashunit::data_set ""
  bashunit::data_set "fetch"
  bashunit::data_set "install now"
}

# @data_provider provider_wrong_usages
function test_the_arguments_::1::_are_a_usage_error() {
  local -a args=()
  read -ra args <<< "$1"

  local output status=0
  output="$(__cairn_run_test::clean "${BASH}" "${CORE}" "${args[@]}")" || status=$?

  assert_equals 2 "${status}"
  assert_contains "usage: cairn.sh install" "${output}"
}

function test_a_failed_install_returns_1() {
  local output status=0
  output="$(__cairn_run_test::clean "${BASH}" "${CORE}" install)" || status=$?

  assert_equals 1 "${status}"
  assert_equals "cairn: error: nothing to install: no cairn_packages.txt in or above ${TMP}" "${output}"
}

function test_the_core_is_executable() {
  assert_equals 0 "$(__cairn_run_test::clean "${CORE}" --help >/dev/null; echo $?)"
}

function test_runs_through_a_symlink_on_path() {
  mkdir "${TMP}/bin"
  ln -s "${CORE}" "${TMP}/bin/cairn.sh"

  assert_contains "usage: " "$(cd "${TMP}" && env -i PATH="${TMP}/bin:${PATH}" cairn.sh --help 2>&1)"
}

# `exec` keeps the PID the load guard compares.
function test_runs_with_the_guard_of_the_process_it_replaces() {
  assert_equals "$(__cairn_run_test::clean "${BASH}" "${CORE}" --help)" \
    "$(__cairn_run_test::clean "${BASH}" -c 'set -a; . "$1"; set +a; exec "${BASH}" "$1" --help' _ "${CORE}")"
}

function provider_ways_of_sourcing() {
  bashunit::data_set "bash -c" '. "$1"; echo "sourced $?"'
  bashunit::data_set "a function" 'load() { . "$1"; }; load "$1"; echo "sourced $?"'
  bashunit::data_set "set -e" 'set -euo pipefail; . "$1"; echo "sourced $?"'
  bashunit::data_set "standard input" 'set -- install; . /dev/stdin < "$0"; echo "sourced $?"'
}

# The core is also $0 and the script has an argument, `install`: neither may
# make it run.
# @data_provider provider_ways_of_sourcing
function test_sourcing_from_::1::_only_defines() {
  assert_equals "sourced 0" "$(__cairn_run_test::clean "${BASH}" -c "$2" "${CORE}" "${CORE}" install)"
}

function test_sourcing_from_a_script_only_defines() {
  echo '. "$2"; echo "sourced $?"' > "${TMP}/script"

  assert_equals "sourced 0" "$(__cairn_run_test::clean "${BASH}" script install "${CORE}")"
}
