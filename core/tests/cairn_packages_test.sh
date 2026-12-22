#!/usr/bin/env bash
# shellcheck disable=SC2016 # fixture scripts expand their own variables
# shellcheck disable=SC2329 # the core calls the mocked commands
# The declarations, the version rules, and how `require` finds the packages.
# curl, tar and the SHA-256 command are mocked: installs run in the test's own
# shell, the only one a mock reaches. cairn_packages_install_test.sh runs the
# real ones.

CORE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cairn.sh"

function set_up() {
  TMP="$(bashunit::temp_dir)"
  APP="${TMP}/app"
  SRC="${TMP}/src"
  mkdir -p "${APP}/lib" "${APP}/bin" "${SRC}"
  cp "${CORE}" "${APP}/lib/cairn.sh"
  __cairn_packages_test::write "${APP}/bin/app" \
    'set -euo pipefail' \
    '. "${BASH_SOURCE[0]%/*}/../lib/cairn.sh"' \
    'require strings' \
    'strings::version'

  # Points this shell's core at the project.
  __CAIRN_PACKAGES_FILE="${APP}/cairn_packages.txt"
  __CAIRN_PACKAGES_NO_FILE=""
  __CAIRN_REQUIRE_PATHS=()

  # Serves https://example.com/ from ${SRC}, and records its arguments.
  curl() {
    printf '%s\n' "$*" > "${TMP}/curl_args"
    local url="${!#}"
    while [[ "$1" != -o ]]; do shift; done
    cp "${SRC}/${url#https://example.com/}" "$2" 2>/dev/null
  }
  # A fake archive holds the path of the folder to unpack, on its second line.
  tar() {
    local folder; { read -r _; read -r folder; } < "$2"
    cp -R "${folder}/." "${!#}/"
  }
  sha256sum() {
    local line; read -r line
    echo "$(__cairn_packages_test::fake_hash "${line}")  -"
  }
}

# Prints 64 hex digits made from a text of up to 32 characters.
function __cairn_packages_test::fake_hash() {
  local text="$1" hex="" i
  for (( i = 0; i < 32; i++ )); do
    if (( i < ${#text} )); then printf -v hex '%s%02x' "${hex}" "'${text:i:1}"; else hex+="00"; fi
  done
  echo "${hex}"
}

function __cairn_packages_test::write() {
  local file="$1"; shift
  mkdir -p "${file%/*}"
  printf '%s\n' "$@" > "${file}"
}

# Runs bash in a clean child, from `/`.
function __cairn_packages_test::bash() {
  (cd / && env -i PATH="${PATH}" HOME="${TMP}" "${BASH}" "$@" 2>&1)
}

# Publishes a script. Its first line is what its fake hash is made from.
function __cairn_packages_test::publish_script() {
  local name="$1" version="$2"
  __cairn_packages_test::write "${SRC}/${version}/${name}.sh" "# ${name} ${version}" \
    "${name}::version() { echo '${name} ${version}'; }"
}

# Publishes a fake archive, with the given lines as its cairn_packages.txt.
function __cairn_packages_test::publish_archive() {
  local name="$1" version="$2" root="${TMP}/build/$1-$2"; shift 2
  __cairn_packages_test::write "${root}/${name}/index.sh" "# ${name} ${version}"
  (( $# == 0 )) || __cairn_packages_test::write "${root}/${name}/cairn_packages.txt" "$@"
  __cairn_packages_test::write "${SRC}/${version}/${name}.tar.gz" "# ${name} ${version}" "${root}"
}

# Prints the line declaring a published package.
function __cairn_packages_test::use() {
  local name="$1" version="$2" ext=sh
  [[ -f "${SRC}/${version}/${name}.sh" ]] || ext=tar.gz
  printf '%s %s https://example.com/{version}/%s.%s\n' "${name}" "${version}" \
    "${name}" "${ext}"
}

# Prints the line of the lock for a published package.
function __cairn_packages_test::lock_line() {
  echo "$1 $2 $(__cairn_packages_test::fake_hash "# $1 $2")"
}

function __cairn_packages_test::declare() {
  __cairn_packages_test::write "${APP}/cairn_packages.txt" "$@"
}

# Declares strings 1.2.0, published but not installed.
function __cairn_packages_test::declare_strings() {
  __cairn_packages_test::publish_script strings 1.2.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use strings 1.2.0)"
}

# Leaves the project as after an install of strings 1.2.0.
function __cairn_packages_test::install_strings() {
  __cairn_packages_test::declare_strings
  mkdir "${APP}/cairn_packages"
  cp "${SRC}/1.2.0/strings.sh" "${APP}/cairn_packages/"
  cp "${APP}/cairn_packages.txt" "${APP}/cairn_packages/.installed"
  __cairn_packages_test::lock_line strings 1.2.0 > "${APP}/cairn_packages.lock"
  cp "${APP}/cairn_packages.lock" "${APP}/cairn_packages/.lock"
}

# Prints the names in cairn_packages/ on one line.
function __cairn_packages_test::installed() {
  local -a names
  mapfile -t names < <(ls -A "${APP}/cairn_packages")
  echo "${names[*]}"
}

function __cairn_packages_test::assert_install_fails() {
  local message="$1" output status=0
  output="$(cairn::packages::install 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "${message}" "${output}"
}

# ---------------------------------------------------------------------------
# Finding the declarations
# ---------------------------------------------------------------------------

function test_a_script_loads_an_installed_package() {
  __cairn_packages_test::install_strings

  assert_equals "strings 1.2.0" "$(__cairn_packages_test::bash "${APP}/bin/app")"
}

function test_a_script_started_by_a_relative_path_loads_it() {
  __cairn_packages_test::install_strings

  assert_equals "strings 1.2.0" "$(cd "${APP}" && env -i PATH="${PATH}" "${BASH}" bin/app 2>&1)"
}

function test_a_script_in_a_nested_folder_loads_it() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/tests/unit/a" '. "$1"; require strings; strings::version'

  assert_equals "strings 1.2.0" "$(__cairn_packages_test::bash "${APP}/tests/unit/a" "${APP}/lib/cairn.sh")"
}

function test_a_script_using_a_core_outside_the_project_loads_it() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/bin/app" '. "$1"; require strings; strings::version'

  assert_equals "strings 1.2.0" "$(__cairn_packages_test::bash "${APP}/bin/app" "${CORE}")"
}

function test_a_moved_project_keeps_its_install() {
  __cairn_packages_test::install_strings
  mv "${APP}" "${TMP}/moved"

  assert_equals "strings 1.2.0" "$(__cairn_packages_test::bash "${TMP}/moved/bin/app")"
}

function test_a_nested_project_uses_its_own_declarations() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/sub/cairn_packages.txt" '# none'
  __cairn_packages_test::write "${APP}/sub/app" '. "$1"; require strings'

  assert_contains "cd ${APP}/sub/ && bash ${CORE} install" \
    "$(__cairn_packages_test::bash "${APP}/sub/app" "${CORE}")"
}

function test_loading_ignores_the_declarations_of_the_current_directory() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${TMP}/other/cairn_packages.txt" 'echo ran'

  assert_equals "strings 1.2.0" "$(cd "${TMP}/other" && env -i PATH="${PATH}" "${BASH}" "${APP}/bin/app" 2>&1)"
}

function test_install_fails_without_declarations() {
  local output status=0
  output="$(cd "${APP}" && env -i PATH="${PATH}" "${BASH}" lib/cairn.sh install 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "nothing to install: no cairn_packages.txt in or above ${APP}" "${output}"
}

# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

function test_sourcing_the_core_before_an_install_is_silent() {
  __cairn_packages_test::declare_strings
  __cairn_packages_test::write "${APP}/src/greet.sh" 'echo greet'
  __cairn_packages_test::write "${APP}/bin/app" \
    'set -euo pipefail' \
    '. "${BASH_SOURCE[0]%/*}/../lib/cairn.sh"' \
    'cairn::path::register ../src' \
    'require greet'

  assert_equals "greet" "$(__cairn_packages_test::bash "${APP}/bin/app")"
}

function test_loading_needs_no_external_command() {
  __cairn_packages_test::install_strings

  assert_equals "strings 1.2.0" "$(cd / && env -i PATH=/nonexistent "${BASH}" "${APP}/bin/app" 2>&1)"
}

function test_require_prints_the_command_that_installs() {
  __cairn_packages_test::declare_strings

  local output status=0
  output="$(__cairn_packages_test::bash "${APP}/bin/app")" || status=$?

  assert_equals 1 "${status}"
  assert_contains "'strings' not found: the packages are not installed" "${output}"
  assert_string_ends_with "Run: cd ${APP}/ && bash ${APP}/lib/cairn.sh install" "${output}"
}

function test_changed_declarations_ask_for_an_install() {
  __cairn_packages_test::install_strings
  echo '# changed' >> "${APP}/cairn_packages.txt"

  assert_contains "${APP}/cairn_packages.txt changed since" "$(__cairn_packages_test::bash "${APP}/bin/app")"
}

function test_an_undeclared_name_lists_the_installed_folder() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/bin/app" '. "$1"; require nope'

  assert_equals "cairn: error: 'nope' not found in: ${APP}/cairn_packages" \
    "$(__cairn_packages_test::bash "${APP}/bin/app" "${CORE}")"
}

function test_a_name_not_found_says_where_declarations_were_searched() {
  assert_contains "(no cairn_packages.txt in or above ${APP}/bin)" "$(__cairn_packages_test::bash "${APP}/bin/app")"
}

function test_a_cd_before_the_core_is_reported_when_a_name_is_missing() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/bin/app" 'cd /; . "$1"; echo sourced; require strings'

  local output
  output="$(cd "${APP}" && env -i PATH="${PATH}" "${BASH}" bin/app "${CORE}" 2>&1)"

  assert_contains "sourced" "${output}"
  assert_contains "source the core before any cd" "${output}"
}

function test_loads_one_file_of_a_package() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/cairn_packages/web/tests/helper.sh" 'echo helper'
  __cairn_packages_test::write "${APP}/bin/app" '. "$1"; require web/tests/helper'

  assert_equals "helper" "$(__cairn_packages_test::bash "${APP}/bin/app" "${CORE}")"
}

function test_a_package_loads_right_after_its_install() {
  __cairn_packages_test::declare_strings

  cairn::packages::install 2>/dev/null
  require strings

  assert_equals "strings 1.2.0" "$(strings::version)"
}

function test_a_local_copy_wins_over_an_installed_package() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::write "${APP}/src/strings.sh" 'strings::version() { echo local; }'
  __cairn_packages_test::write "${APP}/bin/app" \
    '. "$1"; cairn::path::register ../src; require strings; strings::version'

  assert_equals "local" "$(__cairn_packages_test::bash "${APP}/bin/app" "${CORE}")"
}

function test_a_local_copy_registered_before_the_install_still_wins() {
  __cairn_packages_test::declare_strings
  __cairn_packages_test::write "${APP}/src/strings.sh" 'strings::version() { echo local; }'

  cairn::path::register "${APP}/src"
  cairn::packages::install 2>/dev/null
  require strings

  assert_equals "local" "$(strings::version)"
}

# ---------------------------------------------------------------------------
# Choosing versions
# ---------------------------------------------------------------------------

# What the project, validator and greet need of strings (`-`: nothing), then
# the installed version or the error.
function provider_versions() {
  bashunit::data_set "-" "1.2.0" "1.3.0" "strings 1.3.0"
  bashunit::data_set "1.4.0" "1.2.0" "1.3.0" "strings 1.4.0"
  bashunit::data_set "1.2.0" "1.3.0" "-" "the project declares strings 1.2.0, but validator 1.0.0 needs 1.3.0"
  bashunit::data_set "-" "1.2.0" "2.0.0" "strings is needed in two incompatible versions"
  bashunit::data_set "-" "0.1.5" "0.1.10" "strings 0.1.10"
  bashunit::data_set "-" "0.1.5" "0.2.0" "strings is needed in two incompatible versions"
}

# @data_provider provider_versions
function test_versions_::1::_and_::2::_and_::3::_give_::4::() {
  local version
  for version in 0.1.5 0.1.10 0.2.0 1.2.0 1.3.0 1.4.0 2.0.0; do
    __cairn_packages_test::publish_script strings "${version}"
  done
  local -a needs=()
  [[ "$2" == - ]] || needs=("$(__cairn_packages_test::use strings "$2")")
  __cairn_packages_test::publish_archive validator 1.0.0 "${needs[@]}"
  needs=()
  [[ "$3" == - ]] || needs=("$(__cairn_packages_test::use strings "$3")")
  __cairn_packages_test::publish_archive greet 1.0.0 "${needs[@]}"

  local validator greet own="" output
  validator="$(__cairn_packages_test::use validator 1.0.0)"
  greet="$(__cairn_packages_test::use greet 1.0.0)"
  [[ "$1" == - ]] || own="$(__cairn_packages_test::use strings "$1")"

  # The order of the declarations must not matter.
  local order
  for order in "${validator}"$'\n'"${greet}"$'\n'"${own}" "${own}"$'\n'"${greet}"$'\n'"${validator}"; do
    __cairn_packages_test::declare "${order}"
    output="$(cairn::packages::install 2>&1)" || :
    if [[ "$4" == strings\ [0-9]* ]]; then
      assert_contains "$4 installed" "${output}"
      assert_contains "# $4" "$(cat "${APP}/cairn_packages/strings.sh")"
    else
      assert_contains "$4" "${output}"
    fi
  done
}

function test_packages_can_need_each_other() {
  __cairn_packages_test::publish_archive b 1.0.0
  __cairn_packages_test::publish_archive a 1.0.0 "$(__cairn_packages_test::use b 1.0.0)"
  __cairn_packages_test::publish_archive b 1.0.0 "$(__cairn_packages_test::use a 1.0.0)"
  __cairn_packages_test::declare "$(__cairn_packages_test::use a 1.0.0)"

  local output; output="$(cairn::packages::install 2>&1)"

  assert_contains "a 1.0.0 installed" "${output}"
  assert_contains "b 1.0.0 installed" "${output}"
}

function test_two_sources_of_a_package_are_an_error() {
  __cairn_packages_test::publish_script strings 1.2.0
  local line; line="$(__cairn_packages_test::use strings 1.2.0)"
  __cairn_packages_test::publish_archive validator 1.0.0 "${line/strings.sh/fork.sh}"
  __cairn_packages_test::declare "${line}" "$(__cairn_packages_test::use validator 1.0.0)"

  __cairn_packages_test::assert_install_fails "strings has two sources: https://example.com/{version}/strings.sh (the project)"
}

function test_a_package_declared_twice_by_the_project_is_an_error() {
  __cairn_packages_test::publish_script strings 1.2.0
  local line; line="$(__cairn_packages_test::use strings 1.2.0)"
  __cairn_packages_test::declare "${line}" "${line}"

  __cairn_packages_test::assert_install_fails "the project declares strings twice"
}

# ---------------------------------------------------------------------------
# Installing
# ---------------------------------------------------------------------------

function test_curl_gets_the_url_and_refuses_other_protocols() {
  __cairn_packages_test::declare_strings

  cairn::packages::install 2>/dev/null

  local args; args="$(cat "${TMP}/curl_args")"
  assert_contains "--proto =https,file --proto-redir =https " "${args}"
  assert_string_ends_with " https://example.com/1.2.0/strings.sh" "${args}"
}

function test_install_does_nothing_when_up_to_date() {
  __cairn_packages_test::install_strings

  assert_equals "cairn: info: the packages of ${APP}/cairn_packages.txt are up to date" \
    "$(cairn::packages::install 2>&1)"
  assert_file_not_exists "${TMP}/curl_args"
}

function test_an_archive_without_the_package_is_refused() {
  __cairn_packages_test::publish_archive web 1.0.0
  mv "${TMP}/build/web-1.0.0/web" "${TMP}/build/web-1.0.0/other"
  __cairn_packages_test::declare "$(__cairn_packages_test::use web 1.0.0)"

  __cairn_packages_test::assert_install_fails "the archive of web 1.0.0 has no web/index.sh"
}

function test_only_the_folder_of_the_package_is_installed() {
  __cairn_packages_test::publish_archive web 1.0.0
  mkdir "${TMP}/build/web-1.0.0/web-extra"
  __cairn_packages_test::declare "$(__cairn_packages_test::use web 1.0.0)"

  cairn::packages::install 2>/dev/null

  assert_equals ".installed .lock web" "$(__cairn_packages_test::installed)"
}

# The broken declaration comes last: strings 1.3.0 is already downloaded.
function test_a_failed_update_leaves_the_previous_packages() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::publish_script strings 1.3.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use strings 1.3.0)" \
    "gone 1.0.0 https://example.com/gone.sh"

  __cairn_packages_test::assert_install_fails "can't download gone 1.0.0 (the project)"
  assert_equals ".installed .lock strings.sh" "$(__cairn_packages_test::installed)"
  assert_contains "# strings 1.2.0" "$(cat "${APP}/cairn_packages/strings.sh")"
}

# A replacement removes `.installed` first and writes it last.
function test_an_interrupted_replacement_is_reported_then_repaired() {
  __cairn_packages_test::install_strings
  rm "${APP}/cairn_packages/.installed"
  mkdir "${APP}/cairn_packages/.tmp.killed"

  assert_contains "the packages are not installed" "$(__cairn_packages_test::bash "${APP}/bin/app")"

  cairn::packages::install 2>/dev/null
  assert_equals ".installed .lock strings.sh" "$(__cairn_packages_test::installed)"
}

function test_a_package_no_longer_declared_is_removed() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::publish_script greet 1.0.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use greet 1.0.0)"

  cairn::packages::install 2>/dev/null

  assert_equals ".installed .lock greet.sh" "$(__cairn_packages_test::installed)"
}

# The options that would break the replacement: no globs, or failing ones.
function test_the_options_of_the_caller_do_not_change_the_install() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::publish_script greet 1.0.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use greet 1.0.0)"

  assert_equals "f [:]" "$(
    set -f; shopt -s failglob; IFS=:
    cairn::packages::install 2>/dev/null
    [[ -o noglob ]] && echo "f [${IFS}]"
  )"
  assert_equals ".installed .lock greet.sh" "$(__cairn_packages_test::installed)"
}

# Prints a folder holding only the given commands, to use as PATH.
function __cairn_packages_test::only() {
  local dir command
  dir="$(bashunit::temp_dir)"
  for command in "$@"; do
    ln -s "$(type -P "${command}")" "${dir}/${command}"
  done
  echo "${dir}"
}

function test_hashes_with_shasum_without_sha256sum() {
  echo content > "${TMP}/file"
  unset -f sha256sum
  # Prints its arguments and input where the hash goes, before the file name.
  shasum() {
    local line; read -r line
    local IFS=_; echo "$*:${line}  -"
  }

  assert_equals "-a_256:content" \
    "$(PATH="$(__cairn_packages_test::only)"; __cairn::packages::sha256 "${TMP}/file")"
}

function provider_missing_commands() {
  bashunit::data_set curl
  bashunit::data_set tar
}

# @data_provider provider_missing_commands
function test_a_missing_::1::_fails_the_install() {
  __cairn_packages_test::publish_archive web 1.0.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use web 1.0.0)"
  unset -f "$1"

  local path output status=0
  path="$(__cairn_packages_test::only mkdir mktemp cp mv rm sort)"
  output="$(PATH="${path}"; cairn::packages::install 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "missing required command: $1" "${output}"
}

# ---------------------------------------------------------------------------
# Lock
# ---------------------------------------------------------------------------

# One line per file downloaded, sorted, whatever the order of the declarations.
function test_the_first_install_writes_the_lock() {
  __cairn_packages_test::publish_script strings 1.2.0
  __cairn_packages_test::publish_script strings 1.3.0
  __cairn_packages_test::publish_archive validator 1.0.0 "$(__cairn_packages_test::use strings 1.2.0)"
  __cairn_packages_test::declare "$(__cairn_packages_test::use validator 1.0.0)" \
    "$(__cairn_packages_test::use strings 1.3.0)"

  local output; output="$(cairn::packages::install 2>&1)"

  assert_contains "updated ${APP}/cairn_packages.lock: commit it" "${output}"
  assert_equals "$(
    __cairn_packages_test::lock_line strings 1.2.0
    __cairn_packages_test::lock_line strings 1.3.0
    __cairn_packages_test::lock_line validator 1.0.0
  )" "$(cat "${APP}/cairn_packages.lock")"
}

function test_a_clone_installs_the_locked_files() {
  __cairn_packages_test::install_strings
  rm -r "${APP}/cairn_packages"

  local output; output="$(cairn::packages::install 2>&1)"

  assert_contains "strings 1.2.0 installed" "${output}"
  assert_not_contains "updated" "${output}"
}

function test_a_file_changed_since_it_was_locked_is_refused() {
  __cairn_packages_test::install_strings
  rm -r "${APP}/cairn_packages"
  echo '# changed' > "${SRC}/1.2.0/strings.sh"
  local line; line="$(__cairn_packages_test::lock_line strings 1.2.0)"

  __cairn_packages_test::assert_install_fails "expected SHA-256 ${line##* }, got "
  assert_file_not_exists "${APP}/cairn_packages/strings.sh"
  assert_equals "${line}" "$(cat "${APP}/cairn_packages.lock")"
}

function test_deleting_a_line_of_the_lock_accepts_the_new_file() {
  __cairn_packages_test::install_strings
  echo '# changed' > "${SRC}/1.2.0/strings.sh"
  : > "${APP}/cairn_packages.lock"

  cairn::packages::install 2>/dev/null

  assert_equals "strings 1.2.0 $(__cairn_packages_test::fake_hash '# changed')" "$(cat "${APP}/cairn_packages.lock")"
  assert_equals "# changed" "$(cat "${APP}/cairn_packages/strings.sh")"
}

function test_a_deleted_lock_is_written_again() {
  __cairn_packages_test::install_strings
  rm "${APP}/cairn_packages.lock"

  cairn::packages::install 2>/dev/null

  assert_equals "$(__cairn_packages_test::lock_line strings 1.2.0)" "$(cat "${APP}/cairn_packages.lock")"
}

function test_an_upgrade_replaces_the_line_of_the_lock() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::publish_script strings 1.3.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use strings 1.3.0)"

  cairn::packages::install 2>/dev/null

  assert_equals "$(__cairn_packages_test::lock_line strings 1.3.0)" "$(cat "${APP}/cairn_packages.lock")"
}

function test_a_failed_install_keeps_the_lock() {
  __cairn_packages_test::install_strings
  __cairn_packages_test::publish_script greet 1.0.0
  __cairn_packages_test::declare "$(__cairn_packages_test::use greet 1.0.0)" \
    "gone 1.0.0 https://example.com/gone.sh"

  __cairn_packages_test::assert_install_fails "can't download gone 1.0.0"
  assert_equals "$(__cairn_packages_test::lock_line strings 1.2.0)" "$(cat "${APP}/cairn_packages.lock")"
}

function test_a_merge_conflict_in_the_lock_is_an_error() {
  __cairn_packages_test::declare_strings
  echo '<<<<<<< HEAD' > "${APP}/cairn_packages.lock"

  __cairn_packages_test::assert_install_fails "${APP}/cairn_packages.lock has an invalid line: '<<<<<<< HEAD'"
}

# Only an install reads the lock.
function test_loading_does_not_need_the_lock() {
  __cairn_packages_test::install_strings
  rm "${APP}/cairn_packages.lock"

  assert_equals "strings 1.2.0" "$(__cairn_packages_test::bash "${APP}/bin/app")"
}

# ---------------------------------------------------------------------------
# Declarations
# ---------------------------------------------------------------------------

function provider_invalid_declarations() {
  bashunit::data_set "Strings 1.2.0 https://x/a.sh" "invalid package name 'Strings'"
  bashunit::data_set "log 1.2.0 https://x/a.sh" "package name 'log' is reserved by the core"
  bashunit::data_set "strings 1.2 https://x/a.sh" "'1.2' is not a version"
  bashunit::data_set "strings 1.2.0 http://x/a.sh" "'http://x/a.sh' is not an https:// or file:// URL"
  bashunit::data_set "strings 1.2.0 https://x/a.zip" "ending in .sh or .tar.gz"
  bashunit::data_set "strings 1.2.0 https://x/a.sh abc" "expected '<name> <version> <url>', got 'strings 1.2.0 https://x/a.sh abc'"
  bashunit::data_set "strings 1.2.0" "expected '<name> <version> <url>', got 'strings 1.2.0'"
}

# @data_provider provider_invalid_declarations
function test_declaring_::1::_fails() {
  __cairn_packages_test::declare "$1"

  __cairn_packages_test::assert_install_fails "$2"
}

function test_an_invalid_declaration_is_located() {
  __cairn_packages_test::publish_archive web 1.0.0 '# comment' '' 'strings'
  __cairn_packages_test::declare "$(__cairn_packages_test::use web 1.0.0)"

  __cairn_packages_test::assert_install_fails "cairn_packages.txt, line 3 (web 1.0.0): "
}

function test_reads_comments_blank_lines_and_spacing() {
  __cairn_packages_test::publish_script strings 1.2.0
  __cairn_packages_test::declare '# Text helpers' '' '  # indented' \
    $'  strings \t 1.2.0   https://example.com/{version}/strings.sh  '

  assert_contains "strings 1.2.0 installed" "$(cairn::packages::install 2>&1)"
}

function test_reads_a_last_line_without_a_newline() {
  __cairn_packages_test::publish_script strings 1.2.0
  printf '%s' "$(__cairn_packages_test::use strings 1.2.0)" > "${APP}/cairn_packages.txt"

  assert_contains "strings 1.2.0 installed" "$(cairn::packages::install 2>&1)"
}

function test_a_declaration_is_never_run() {
  __cairn_packages_test::publish_archive web 1.0.0 "\$(touch ${TMP}/ran) 1.0.0 https://x/a.sh"
  __cairn_packages_test::declare "$(__cairn_packages_test::use web 1.0.0)"

  __cairn_packages_test::assert_install_fails "cairn_packages.txt, line 1 (web 1.0.0): "
  assert_file_not_exists "${TMP}/ran"
}
