#!/usr/bin/env bash

# The tests bootstrap registers the packages folder; these tests count paths.
function set_up() {
  __CAIRN_REQUIRE_PATHS=()
}

# Prints the file __require::find resolves a name to.
function __require_add_path_test::found() {
  __require::find "$1" && printf '%s\n' "${__CAIRN_REQUIRE_RESOLVED}"
}

# A package is a folder holding index.sh.
function __require_add_path_test::make_package() {
  local root="$1" name="$2"
  mkdir -p "${root}/${name}"
  : > "${root}/${name}/index.sh"
}

function test_finds_a_package_in_a_registered_path() {
  local dir
  dir="$(bashunit::temp_dir)"
  __require_add_path_test::make_package "${dir}" web
  require::add_path "${dir}"

  assert_equals "${dir}/web/index.sh" "$(__require_add_path_test::found web)"
}

function test_searches_every_registered_path() {
  local first second
  first="$(bashunit::temp_dir)"
  second="$(bashunit::temp_dir)"
  __require_add_path_test::make_package "${second}" web
  require::add_path "${first}"
  require::add_path "${second}"

  assert_equals "${second}/web/index.sh" "$(__require_add_path_test::found web)"
}

function test_first_registered_path_wins() {
  local first second
  first="$(bashunit::temp_dir)"
  second="$(bashunit::temp_dir)"
  __require_add_path_test::make_package "${first}" web
  __require_add_path_test::make_package "${second}" web
  require::add_path "${first}"
  require::add_path "${second}"

  assert_equals "${first}/web/index.sh" "$(__require_add_path_test::found web)"
}

function test_a_folder_without_its_entry_module_is_not_a_package() {
  local first second
  first="$(bashunit::temp_dir)"
  second="$(bashunit::temp_dir)"
  mkdir -p "${first}/web"
  __require_add_path_test::make_package "${second}" web
  require::add_path "${first}"
  require::add_path "${second}"

  assert_equals "${second}/web/index.sh" "$(__require_add_path_test::found web)"
}

function test_adding_a_path_twice_is_a_noop() {
  local dir
  dir="$(bashunit::temp_dir)"

  require::add_path "${dir}"
  require::add_path "${dir}"
  (cd "${dir}/.." && require::add_path "./${dir##*/}")

  assert_equals 1 "${#__CAIRN_REQUIRE_PATHS[@]}"
}

function test_a_relative_path_is_stored_absolute() {
  local dir found
  dir="$(bashunit::temp_dir)"
  __require_add_path_test::make_package "${dir}" web

  cd "${dir}/.." || return
  require::add_path "./${dir##*/}"
  cd / || return
  found="$(__require_add_path_test::found web)"

  assert_equals "${dir}/web/index.sh" "${found}"
}

function test_a_relative_path_ignores_cdpath() {
  local root
  root="$(bashunit::temp_dir)"
  mkdir -p "${root}/a/pk" "${root}/b/pk"

  cd "${root}/b" || return
  CDPATH="${root}/a" require::add_path pk

  assert_equals 1 "${#__CAIRN_REQUIRE_PATHS[@]}"
  assert_equals "${root}/b/pk" "${__CAIRN_REQUIRE_PATHS[0]}"
}

function test_add_path_exits_for_a_missing_directory() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"

  output="$( (require::add_path "${dir}/nope"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "require: error: " "${output}"
  assert_contains "package path '${dir}/nope' is not a directory" "${output}"
  assert_not_contains "after" "${output}"
  assert_equals 0 "${#__CAIRN_REQUIRE_PATHS[@]}"
}

function test_add_path_exits_for_a_file() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  : > "${dir}/file"

  output="$( (require::add_path "${dir}/file"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "is not a directory" "${output}"
  assert_not_contains "after" "${output}"
}

function test_add_path_exits_with_more_than_one_folder() {
  local first second output status=0
  first="$(bashunit::temp_dir)"
  second="$(bashunit::temp_dir)"

  output="$( (require::add_path "${first}" "${second}"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "require::add_path takes one folder, got 2" "${output}"
  assert_not_contains "after" "${output}"
  assert_equals 0 "${#__CAIRN_REQUIRE_PATHS[@]}"
}

function test_add_path_exits_without_a_folder() {
  local output status=0

  output="$( (require::add_path; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "require::add_path takes one folder, got 0" "${output}"
  assert_not_contains "after" "${output}"
}

function test_find_fails_and_lists_searched_paths() {
  local first second output status=0
  first="$(bashunit::temp_dir)"
  second="$(bashunit::temp_dir)"
  require::add_path "${first}"
  require::add_path "${second}"

  output="$(__require::find nope 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "'nope' not found in: ${first}, ${second}" "${output}"
}

function test_find_fails_without_registered_paths() {
  local output status=0

  output="$(__require::find web 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "call require::add_path first" "${output}"
}

function provider_invalid_names() {
  bashunit::data_set "Foo"
  bashunit::data_set "a_b"
  bashunit::data_set "../x"
  bashunit::data_set "-a"
  bashunit::data_set ""
  bashunit::data_set "Foo/x"
}

# @data_provider provider_invalid_names
function test_find_rejects_the_invalid_name_::1::() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  require::add_path "${dir}"

  output="$(__require::find "$1" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "invalid package name '${1%%/*}'" "${output}"
}

function provider_reserved_names() {
  bashunit::data_set "log"
  bashunit::data_set "require"
  bashunit::data_set "cairn"
  bashunit::data_set "cairn/tests/x"
}

# @data_provider provider_reserved_names
function test_find_rejects_the_reserved_name_::1::() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  require::add_path "${dir}"
  __require_add_path_test::make_package "${dir}" "${1%%/*}"

  output="$(__require::find "$1" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "package name '${1%%/*}' is reserved by the core" "${output}"
}

function test_finds_a_one_file_module() {
  local dir
  dir="$(bashunit::temp_dir)"
  : > "${dir}/web.sh"
  require::add_path "${dir}"

  assert_equals "${dir}/web.sh" "$(__require_add_path_test::found web)"
}

function test_find_fails_when_a_name_is_ambiguous() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  : > "${dir}/web.sh"
  __require_add_path_test::make_package "${dir}" web
  require::add_path "${dir}"

  output="$(__require::find web 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "'web' is ambiguous in ${dir}: both web.sh and web/index.sh exist" "${output}"
}

# Ambiguity is checked per folder: across folders, the first path wins.
function test_a_one_file_module_in_an_earlier_path_wins() {
  local first second output status=0
  first="$(bashunit::temp_dir)"
  second="$(bashunit::temp_dir)"
  : > "${first}/web.sh"
  __require_add_path_test::make_package "${second}" web
  require::add_path "${first}"
  require::add_path "${second}"

  output="$(__require_add_path_test::found web 2>&1)" || status=$?

  assert_equals 0 "${status}"
  assert_equals "${first}/web.sh" "${output}"
}

function provider_names_leaving_their_package() {
  bashunit::data_set "a/../b"
  bashunit::data_set "a//b"
  bashunit::data_set "a/./b"
  bashunit::data_set "a/"
}

# @data_provider provider_names_leaving_their_package
function test_find_rejects_::1::_leaving_its_package() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  require::add_path "${dir}"

  output="$(__require::find "$1" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "must name a file inside package 'a'" "${output}"
}

function test_find_strips_the_sh_extension() {
  local dir
  dir="$(bashunit::temp_dir)"
  __require_add_path_test::make_package "${dir}" web
  require::add_path "${dir}"

  assert_equals "${dir}/web/index.sh" "$(__require_add_path_test::found web.sh)"
}
