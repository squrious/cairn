#!/usr/bin/env bash

# A copy of the bootstrap with the core, in a tree the test fills: the real
# repo layout must not matter here.
function make_bootstrap_tree() {
  local root; root="$(dirname "${TEST_BOOTSTRAP}")/.."
  local dir; dir="$(bashunit::temp_dir)"
  mkdir -p "${dir}/core" "${dir}/packages" "${dir}/tests"
  cp "${root}/core/cairn.sh" "${dir}/core/"
  cp "${TEST_BOOTSTRAP}" "${dir}/tests/"
  echo "${dir}"
}

function test_bootstrap_can_be_sourced() {
  local dir; dir="$(make_bootstrap_tree)"

  local code=0
  # shellcheck disable=SC2016 # expanded by the child shell, not this one
  "${BASH}" -c '. "$1"' _ "${dir}/tests/bootstrap.sh" >/dev/null 2>&1 || code=$?

  assert_equals 0 "${code}"
}

function test_a_child_sourcing_test_bootstrap_finds_packages() {
  local dir; dir="$(make_bootstrap_tree)"
  mkdir -p "${dir}/packages/widget"
  touch "${dir}/packages/widget/index.sh"

  local output
  # shellcheck disable=SC2016 # expanded by the child shell, not this one
  output="$("${BASH}" -c '. "$1"; __require::find widget && echo "${__CAIRN_REQUIRE_RESOLVED}"' _ "${dir}/tests/bootstrap.sh")"

  assert_equals "${dir}/packages/widget/index.sh" "${output}"
}

# `. bootstrap.sh` from tests/ gives BASH_SOURCE[0] without any slash.
function test_bootstrap_can_be_sourced_by_a_bare_file_name() {
  local dir; dir="$(make_bootstrap_tree)"

  local code=0
  (cd "${dir}/tests" && "${BASH}" -c 'source bootstrap.sh' >/dev/null 2>&1) || code=$?

  assert_equals 0 "${code}"
}
