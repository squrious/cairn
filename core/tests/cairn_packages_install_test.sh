#!/usr/bin/env bash
# @tags integration
# shellcheck disable=SC2016 # fixture scripts expand their own variables
# `cairn.sh install` with the real curl, tar and SHA-256 command, on packages
# published as file:// URLs. The rules are tested in cairn_packages_test.sh.

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

function set_up() {
  TMP="$(bashunit::temp_dir)"
  APP="${TMP}/app"
  SRC="${TMP}/src"
  mkdir -p "${APP}/lib" "${SRC}"
  cp "${CORE}" "${APP}/lib/cairn.sh"

  __cairn_packages_install_test::write "${SRC}/strings-1.2.0.sh" "strings::version() { echo 'strings 1.2.0'; }"
  __cairn_packages_install_test::write "${APP}/bin/app" \
    'set -euo pipefail' \
    '. "$(dirname "${BASH_SOURCE[0]}")/../lib/cairn.sh"' \
    'require strings' \
    'strings::version'
}

function __cairn_packages_install_test::write() {
  local file="$1"; shift
  mkdir -p "${file%/*}"
  printf '%s\n' "$@" > "${file}"
}

function __cairn_packages_install_test::declare() {
  __cairn_packages_install_test::write "${APP}/cairn_packages.txt" "$@"
}

# Prints the line declaring <name> <version>, published as a .sh or .tar.gz.
function __cairn_packages_install_test::use() {
  local name="$1" version="$2" ext="$3"
  printf '%s %s file://%s/%s-{version}.%s\n' "${name}" "${version}" \
    "${SRC}" "${name}" "${ext}"
}

function __cairn_packages_install_test::install() {
  (cd "${APP}" && env -i PATH="${PATH}" HOME="${TMP}" "${BASH}" lib/cairn.sh install 2>&1)
}

function __cairn_packages_install_test::run_app() {
  (cd / && env -i PATH="${PATH}" "${BASH}" "${APP}/bin/app" "$@" 2>&1)
}

function test_installs_a_script_then_loads_it() {
  __cairn_packages_install_test::declare "$(__cairn_packages_install_test::use strings 1.2.0 sh)"

  assert_contains "strings 1.2.0 installed" "$(__cairn_packages_install_test::install)"
  assert_equals "strings 1.2.0" "$(__cairn_packages_install_test::run_app)"
}

function test_installs_an_archive_and_what_it_declares() {
  local root="${TMP}/build"
  __cairn_packages_install_test::write "${root}/validator/index.sh" 'require strings' 'require ./src/run'
  __cairn_packages_install_test::write "${root}/validator/src/run.sh" 'validator::run() { strings::version; }'
  __cairn_packages_install_test::write "${root}/validator/cairn_packages.txt" \
    "$(__cairn_packages_install_test::use strings 1.2.0 sh)"
  tar -czf "${SRC}/validator-1.0.0.tar.gz" -C "${root}" validator
  __cairn_packages_install_test::declare "$(__cairn_packages_install_test::use validator 1.0.0 tar.gz)"
  __cairn_packages_install_test::write "${APP}/bin/app" '. "$1"; require validator; validator::run'

  __cairn_packages_install_test::install >/dev/null

  assert_equals "strings 1.2.0" "$(__cairn_packages_install_test::run_app "${CORE}")"
}

function test_the_command_in_the_error_of_require_installs() {
  __cairn_packages_install_test::declare "$(__cairn_packages_install_test::use strings 1.2.0 sh)"

  local output; output="$(__cairn_packages_install_test::run_app)"
  (cd / && env -i PATH="${PATH}" "${BASH}" -c "${output##*Run: }" >/dev/null 2>&1)

  assert_equals "strings 1.2.0" "$(__cairn_packages_install_test::run_app)"
}

function test_installs_from_a_subfolder() {
  __cairn_packages_install_test::declare "$(__cairn_packages_install_test::use strings 1.2.0 sh)"

  (cd "${APP}/bin" && env -i PATH="${PATH}" "${BASH}" "${CORE}" install 2>/dev/null)

  assert_file_exists "${APP}/cairn_packages/strings.sh"
}

# The SHA-256 of "abc" in FIPS 180-2.
function test_locks_the_hash_of_the_file() {
  printf abc > "${SRC}/abc.sh"
  __cairn_packages_install_test::declare "abc 1.0.0 file://${SRC}/abc.sh"

  __cairn_packages_install_test::install >/dev/null

  assert_equals "abc 1.0.0 ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" \
    "$(cat "${APP}/cairn_packages.lock")"
}

function test_refuses_a_file_changed_since_it_was_locked() {
  __cairn_packages_install_test::declare "$(__cairn_packages_install_test::use strings 1.2.0 sh)"
  __cairn_packages_install_test::install >/dev/null
  rm -r "${APP}/cairn_packages"
  echo '# changed' >> "${SRC}/strings-1.2.0.sh"

  local output status=0
  output="$(__cairn_packages_install_test::install)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "strings 1.2.0 is not the file that was locked" "${output}"
}

function test_a_file_that_is_not_an_archive_fails() {
  echo "not an archive" > "${SRC}/validator-1.0.0.tar.gz"
  __cairn_packages_install_test::declare "$(__cairn_packages_install_test::use validator 1.0.0 tar.gz)"

  local output status=0
  output="$(__cairn_packages_install_test::install)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "the archive of validator 1.0.0 has no validator/index.sh" "${output}"
}

function test_a_failed_download_keeps_the_previous_packages() {
  local line; line="$(__cairn_packages_install_test::use strings 1.2.0 sh)"
  __cairn_packages_install_test::declare "${line}"
  __cairn_packages_install_test::install >/dev/null

  __cairn_packages_install_test::declare "gone 1.0.0 file://${SRC}/gone.sh"
  local output status=0
  output="$(__cairn_packages_install_test::install)" || status=$?
  assert_equals 1 "${status}"
  assert_contains "can't download gone 1.0.0" "${output}"

  __cairn_packages_install_test::declare "${line}"
  assert_equals "strings 1.2.0" "$(__cairn_packages_install_test::run_app)"
}
