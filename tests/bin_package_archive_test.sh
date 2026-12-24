#!/usr/bin/env bash
# @tags integration
# shellcheck disable=SC2016 # fixture scripts expand their own variables
# bin/package-archive runs in a temp repo that holds the real script, core and
# validator package. It needs the real git, and tar and curl to install the
# archive the way a project does.

ARCHIVE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

function set_up() {
  # No host setting (identity, signing, hooks) may change the result.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

  TMP="$(bashunit::temp_dir)"
  REPO="${TMP}/repo"
  mkdir -p "${REPO}/bin" "${REPO}/packages"
  cp "${ARCHIVE_ROOT}/bin/package-archive" "${REPO}/bin/"
  cp -R "${ARCHIVE_ROOT}/packages/validator" "${REPO}/packages/"

  git -C "${REPO}" init -q -b main
  git -C "${REPO}" add -A
  git -C "${REPO}" commit -q -m "chore: fixture"
}

function __bin_package_archive_test::entries() {
  tar -tzf "${1}" | sort
}

function test_holds_one_folder_without_the_tests() {
  "${REPO}/bin/package-archive" validator "${TMP}/validator.tar.gz"

  local entries
  entries="$(__bin_package_archive_test::entries "${TMP}/validator.tar.gz")"

  assert_contains "validator/index.sh" "${entries}"
  assert_contains "validator/resources/constraints.yaml" "${entries}"
  assert_contains "validator/bashunit/assertions.sh" "${entries}"
  assert_contains "validator/README.md" "${entries}"
  assert_not_contains "validator/tests" "${entries}"
  assert_empty "$(grep -v '^validator/' <<< "${entries}")"
}

function test_reads_the_output_from_the_current_folder() {
  (cd "${TMP}" && "${REPO}/bin/package-archive" validator out.tar.gz)

  assert_file_exists "${TMP}/out.tar.gz"
}

function test_takes_the_commit_not_the_working_tree() {
  echo "# changed" >> "${REPO}/packages/validator/index.sh"
  touch "${REPO}/packages/validator/untracked.sh"

  "${REPO}/bin/package-archive" validator "${TMP}/validator.tar.gz"

  mkdir "${TMP}/out"
  tar -xzf "${TMP}/validator.tar.gz" -C "${TMP}/out"
  assert_files_equals "${ARCHIVE_ROOT}/packages/validator/index.sh" "${TMP}/out/validator/index.sh"
  assert_file_not_exists "${TMP}/out/validator/untracked.sh"
}

function test_refuses_a_package_missing_at_head() {
  mkdir "${REPO}/packages/new"
  touch "${REPO}/packages/new/index.sh"

  local output status=0
  output="$("${REPO}/bin/package-archive" new "${TMP}/new.tar.gz" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "no package 'new' at HEAD" "${output}"
  assert_file_not_exists "${TMP}/new.tar.gz"
}

function test_needs_a_package_and_an_output() {
  local output status=0
  output="$("${REPO}/bin/package-archive" validator 2>&1)" || status=$?

  assert_equals 2 "${status}"
  assert_contains "usage: bin/package-archive <package> <output.tar.gz>" "${output}"
}

# What a project gets from the release: the package and its assertions, loaded
# from cairn_packages/.
function test_installs_then_loads_the_package_and_its_assertions() {
  "${REPO}/bin/package-archive" validator "${TMP}/validator.tar.gz"

  local app="${TMP}/app"
  mkdir -p "${app}/lib"
  cp "${ARCHIVE_ROOT}/core/cairn.sh" "${app}/lib/cairn.sh"
  echo "validator 0.3.0 file://${TMP}/validator.tar.gz" > "${app}/cairn_packages.txt"
  printf '%s\n' \
    'set -euo pipefail' \
    '. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"' \
    'require validator' \
    'require validator/bashunit/assertions' \
    'type -t validator::assert_validation_errors' \
    'validator::validate_node "{port: 0}" "properties: {name: {required: true}}"' \
    > "${app}/app.sh"

  local output status=0
  output="$(cd "${app}" && env -i PATH="${PATH}" HOME="${TMP}" "${BASH}" lib/cairn.sh install 2>&1)" || status=$?
  assert_equals 0 "${status}"
  assert_file_exists "${app}/cairn_packages/validator/index.sh"

  output="$(cd / && env -i PATH="${PATH}" "${BASH}" "${app}/app.sh" 2>&1)"

  assert_equals "function
- path: port
  message: 'Unknown key, should be one of: ''name'''
- path: name
  message: Key is required" "${output}"
}
