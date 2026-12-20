#!/usr/bin/env bash
# shellcheck disable=SC2016 # the child shells expand the single-quoted scripts

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

# Runs a script in a fresh child: this process already loaded the core, and
# exports its functions (bashunit runs the bootstrap under `set -a`).
function __cairn_test::clean_bash() {
  local script="$1"; shift
  env -i PATH="${PATH}" bash -c "${script}" _ "$@"
}

function test_sourcing_twice_keeps_the_process_alive() {
  local output
  output="$(__cairn_test::clean_bash '. "$1"; . "$1"; echo alive' "${CORE}" 2>&1)"

  assert_successful_code
  assert_equals "alive" "${output}"
}

function test_sourcing_twice_keeps_existing_state() {
  local level
  level="$(__cairn_test::clean_bash '. "$1"; log::set_level debug; . "$1"; log::get_level' "${CORE}" 2>&1)"

  assert_equals "debug" "${level}"
}

# A load marked once must stay marked: a second load would run the module again.
function test_sourcing_twice_keeps_loaded_files() {
  local root; root="$(bashunit::temp_dir)"
  echo 'COUNT=$(( ${COUNT:-0} + 1 ))' > "${root}/mod.sh"

  local count
  count="$(__cairn_test::clean_bash '
    . "$1"; require "$2/mod"
    . "$1"; require "$2/mod"
    echo "${COUNT}"' "${CORE}" "${root}" 2>&1)"

  assert_equals "1" "${count}"
}

# The header is what a copied `cairn.sh` carries, so an edit of the file's top
# must not drop it unnoticed.
function test_core_carries_its_license() {
  local header
  header="$(sed -n 1,2p "${CORE}")"

  assert_equals "# Copyright (c) 2026 Nicolas Rigaud"$'\n'"# SPDX-License-Identifier: MIT" "${header}"
}

# A plain `declare` in a file sourced from a function is local to it.
function test_sourcing_from_a_function_keeps_global_arrays() {
  local attrs
  attrs="$(__cairn_test::clean_bash '
    load() { . "$1"; }
    load "$1"
    declare -p __CAIRN_LOG_FILE_CHANNELS __CAIRN_LOG_CHANNEL_NUMBERS __CAIRN_REQUIRE_PATHS __CAIRN_REQUIRE_LOADED' "${CORE}" 2>&1)"

  assert_contains "declare -A __CAIRN_LOG_FILE_CHANNELS" "${attrs}"
  assert_contains "declare -A __CAIRN_LOG_CHANNEL_NUMBERS" "${attrs}"
  assert_contains "declare -a __CAIRN_REQUIRE_PATHS" "${attrs}"
  assert_contains "declare -A __CAIRN_REQUIRE_LOADED" "${attrs}"
}

# A parent that exports the guard variable (`set -a`, a user's env) must not
# stop a child process from loading the core: the guard is tied to the PID.
function test_inherited_guard_variable_does_not_skip_loading() {
  local kind
  kind="$(env -i PATH="${PATH}" __CAIRN_LOADED=1 bash -c '. "$1"; type -t log::info' _ "${CORE}" 2>&1)"

  assert_equals "function" "${kind}"
}

# Subshells share the parent's PID and its loaded state, so they must skip the
# core too.
function test_subshell_keeps_the_loaded_core() {
  local output
  output="$(__cairn_test::clean_bash '. "$1"; log::set_level debug; ( . "$1"; log::get_level )' "${CORE}" 2>&1)"

  assert_equals "debug" "${output}"
}

function test_sourcing_sets_no_exit_trap() {
  local output
  output="$(__cairn_test::clean_bash '. "$1"; trap -p EXIT' "${CORE}" 2>&1)"

  assert_empty "${output}"
}

# An app sets its own cleanup before sourcing the core: the core must not
# replace it.
function test_sourcing_keeps_an_existing_exit_trap() {
  local output
  output="$(__cairn_test::clean_bash 'trap "echo bye" EXIT; . "$1"; trap -p EXIT' "${CORE}" 2>&1)"

  assert_contains "echo bye" "${output}"
}

function test_version_prints_a_semver() {
  local version
  version="$(__cairn_test::clean_bash '. "$1"; cairn::version' "${CORE}" 2>&1)"

  assert_matches '^[0-9]+\.[0-9]+\.[0-9]+$' "${version}"
}

function test_version_is_the_same_after_sourcing_twice() {
  local first second
  first="$(__cairn_test::clean_bash '. "$1"; cairn::version' "${CORE}" 2>&1)"
  second="$(__cairn_test::clean_bash '. "$1"; . "$1"; cairn::version' "${CORE}" 2>&1)"

  assert_not_empty "${first}"
  assert_equals "${first}" "${second}"
}
