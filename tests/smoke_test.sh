#!/usr/bin/env bash

# shellcheck disable=SC2016 # fixture packages hold literal shell code

__SMOKE_TEST_PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Prints every package folder, one per line. The root is a parameter so tests
# can use a tree of their own.
function __smoke_test::package_dirs() {
  local root="${1:-${__SMOKE_TEST_PROJECT_DIR}}"

  local dir
  for dir in "${root}"/packages/*/; do
    [[ -d "${dir}" ]] && echo "${dir}"
  done
}

# Requires a package in a subshell, so tests stay independent, and asserts that
# each given function is defined afterwards.
function assert_package_defines() {
  local package="${1}"; shift

  local fn
  for fn in "$@"; do
    assert_equals "function" "$(require "${package}" && type -t "${fn}")"
  done
}

# Sets __SMOKE_TEST_TARGET to the target of a `require` or `cairn::require`
# line and returns 0, or returns 1 when the line is not one.
# `cairn::assert_bin` lines don't match: their argument is a command.
function __smoke_test::require_target() {
  local line="${1}"
  __SMOKE_TEST_TARGET=""
  [[ "${line}" =~ ^(cairn::)?require[[:space:]]+([^[:space:]\|\;\&\#]+) ]] || return 1
  __SMOKE_TEST_TARGET="${BASH_REMATCH[2]}"
}

# Prints one `<file>: <reason>` line per way a package's files depend on
# something they don't declare: its code, every *.sh outside tests/ and
# bashunit/, and its test files, tests/*.sh and bashunit/*.sh. bashunit/ holds
# the assertions that other packages' tests load.
function __smoke_test::violations() {
  local pkg_dir="${1%/}"
  local own; own="$(basename "${pkg_dir}")"
  own="${own//-/_}"
  local dotdot='(^|/)\.\.(/|$)'

  # A `<pkg>/<path>` target loads one file, not the package: it declares no
  # namespace.
  local -a code_files
  mapfile -t code_files < <(find "${pkg_dir}" \( -path "${pkg_dir}/tests" -o -path "${pkg_dir}/bashunit" \) -prune \
    -o -type f -name '*.sh' -print | sort)
  local -A src_declared=()
  local file line word
  for file in "${code_files[@]}"; do
    while IFS= read -r line || [[ -n "${line}" ]]; do
      line="${line#"${line%%[![:space:]]*}"}"
      [[ "${line}" == \#* ]] && continue
      __smoke_test::require_target "${line}" || continue
      word="${__SMOKE_TEST_TARGET}"
      [[ "${word}" == */* ]] || src_declared["${word//-/_}"]=1
    done < "${file}"
  done

  # The core's namespaces, and the package's own: its files share one.
  local -A always=([log]=1 [cairn]=1 ["${own}"]=1)
  local kind rest namespace pkg shown
  local -A declared called problems
  for file in "${code_files[@]}" "${pkg_dir}"/tests/*.sh "${pkg_dir}"/bashunit/*.sh; do
    [[ -f "${file}" ]] || continue
    kind=src
    [[ "${file}" == "${pkg_dir}"/tests/* || "${file}" == "${pkg_dir}"/bashunit/* ]] && kind=tests

    declared=() called=() problems=()
    # The test runner's own namespace.
    [[ "${kind}" == tests ]] && declared[bashunit]=1

    while IFS= read -r line || [[ -n "${line}" ]]; do
      line="${line#"${line%%[![:space:]]*}"}"
      [[ "${line}" == \#* ]] && continue

      if __smoke_test::require_target "${line}"; then
        word="${__SMOKE_TEST_TARGET}"
        if [[ "${word}" == /* || "${word}" =~ ${dotdot} ]]; then
          problems["require '${word}' leaves the package"]=1
        elif [[ "${word}" != */* ]]; then
          declared["${word//-/_}"]=1
        elif [[ "${kind}" == tests && "${word}" != ./* ]]; then
          # A test loads another package's file to call it.
          pkg="${word%%/*}"
          declared["${pkg//-/_}"]=1
        fi
      fi

      [[ "${line}" =~ (^|[^A-Za-z0-9_])PROJECT_DIR ]] && problems["reads PROJECT_DIR"]=1

      # `::1::` in a test's name is a data provider placeholder.
      rest="${line}"
      while [[ "${rest}" =~ ::[0-9]+:: ]]; do
        rest="${rest/"${BASH_REMATCH[0]}"/ }"
      done
      # A `:` before a name skips the inner part of `bashunit::state::fn`: the
      # rest keeps one so the name just after a match doesn't count either.
      while [[ "${rest}" =~ (^|[^A-Za-z0-9_:])(__)?([a-z][a-z0-9_]*):: ]]; do
        called["${BASH_REMATCH[3]}"]=1
        rest=":${rest#*"${BASH_REMATCH[0]}"}"
      done
    done < "${file}"

    for namespace in "${!called[@]}"; do
      [[ -n "${always["${namespace}"]:-}${src_declared["${namespace}"]:-}${declared["${namespace}"]:-}" ]] ||
        problems["calls '${namespace}::' without requiring it"]=1
    done

    if (( ${#problems[@]} )); then
      shown="${file#"${__SMOKE_TEST_PROJECT_DIR}/"}"
      printf '%s\n' "${!problems[@]}" | sort | while IFS= read -r line; do
        printf '%s: %s\n' "${shown}" "${line}"
      done
    fi
  done
}

# Writes a file of a fixture package, under the package's folder.
function __smoke_test::fixture_file() {
  local dir="${1}" path="${2}"; shift 2
  mkdir -p "$(dirname "${dir}/${path}")"
  printf '%s\n' "$@" > "${dir}/${path}"
}

# Writes a fixture package whose module is the given lines, and prints its
# folder.
function __smoke_test::fixture_package() {
  local dir; dir="$(bashunit::temp_dir)/fixture"
  __smoke_test::fixture_file "${dir}" index.sh "$@"
  printf '%s' "${dir}"
}

function test_fancy_logger_defines_its_public_functions() {
  assert_package_defines "fancy-logger" \
    fancy_logger::colors \
    log::format
}

function test_validator_defines_its_public_functions() {
  assert_package_defines "validator" \
    validator::validate_node \
    validator::is_valid \
    validator::eval_constraint
}

# A package without an index.sh would fail at `require` with a "not found" error
# that doesn't say which package lacks it.
function test_every_package_has_an_entry_module() {
  local dir
  while IFS= read -r dir; do
    assert_file_exists "${dir}index.sh"
  done < <(__smoke_test::package_dirs)
}

# Modules too: linters and editors read it to tell a file is Bash.
function test_every_shell_file_starts_with_the_shebang() {
  cd "${__SMOKE_TEST_PROJECT_DIR}" || return
  local -a files
  mapfile -t files < <(git ls-files --cached --others --exclude-standard -- '*.sh' 'bin/*')
  assert_contains "core/cairn.sh" "${files[*]}"

  local file first missing=""
  for file in "${files[@]}"; do
    [[ -f "${file}" ]] || continue
    IFS= read -r first < "${file}"
    [[ "${first}" == "#!/usr/bin/env bash" ]] || missing+="${file} "
  done

  assert_empty "${missing}"
}

function test_violations_reports_a_missing_dependency() {
  local dir
  dir="$(__smoke_test::fixture_package \
    'require third' \
    'fixture::run() {' \
    '  other::fn' \
    '  log::info "hi"' \
    '  __fixture::helper' \
    '}')"

  assert_equals "${dir}/index.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_reads_the_target_of_each_require_line() {
  local dir
  dir="$(__smoke_test::fixture_package \
    'require one # comment' \
    'require two-three' \
    'cairn::require four' \
    'fixture::run() {' \
    '  one::f; two_three::g; four::h' \
    '}')"

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_reports_a_package_file_require_alone_in_src() {
  local dir
  dir="$(__smoke_test::fixture_package \
    'require other/tests/assertions' \
    'fixture::run() {' \
    '  other::fn' \
    '}')"

  assert_equals "${dir}/index.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"

  # Requiring the package itself loads its entry module.
  dir="$(__smoke_test::fixture_package \
    'require other' \
    'require other/tests/assertions' \
    'fixture::run() {' \
    '  other::fn' \
    '}')"

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_reads_a_second_script_under_src() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" src/helpers.sh \
    '__fixture::help() { other::fn; }'

  assert_equals "${dir}/src/helpers.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_reads_code_in_any_folder_but_tests() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" lib/deep/x.sh 'other::fn'
  __smoke_test::fixture_file "${dir}" tests/fixtures/y.sh 'other::fn'

  # Only tests/*.sh are test files: a script deeper in tests/ is not read.
  assert_equals "${dir}/lib/deep/x.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_lets_a_bashunit_file_call_bashunit_and_other_assertions() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" bashunit/assertions.sh \
    'require fixture' \
    'require other/bashunit/assertions' \
    'fixture::assert_ran() {' \
    '  other::assert_x' \
    '  bashunit::assertion_passed' \
    '}'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_reports_a_bashunit_call_in_code() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { bashunit::fail; }')"
  __smoke_test::fixture_file "${dir}" bashunit/deep/x.sh 'other::fn'

  # Only bashunit/*.sh are test files: a script deeper in bashunit/ is not read.
  assert_equals "${dir}/index.sh: calls 'bashunit::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_counts_a_require_in_a_second_script() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { other::fn; }')"
  __smoke_test::fixture_file "${dir}" src/helpers.sh 'require other'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_ignores_comments() {
  local dir
  dir="$(__smoke_test::fixture_package \
    '# see other::fn, PROJECT_DIR and ../x' \
    '# require ../x' \
    'fixture::run() {' \
    '    # and other::fn again' \
    '  :' \
    '}')"

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_reports_an_undeclared_call_in_a_test_file() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'function test_run() {' \
    '  other::fn' \
    '}'

  assert_equals "${dir}/tests/fixture_test.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_allows_the_cairn_namespace() {
  local dir
  dir="$(__smoke_test::fixture_package \
    'fixture::run() {' \
    '  cairn::version' \
    '}')"

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_lets_a_test_call_what_its_package_requires() {
  local dir
  dir="$(__smoke_test::fixture_package 'require other')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'function test_run() {' \
    '  other::fn' \
    '  fixture::run' \
    '  bashunit::temp_dir' \
    '}'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_counts_only_the_first_segment_of_a_nested_name() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'bashunit::state::fn' \
    'other::inner::fn'

  # Only `other::` is reported: `state::` and `inner::` are not namespaces.
  assert_equals "${dir}/tests/fixture_test.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"

  dir="$(__smoke_test::fixture_package 'require other')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'bashunit::state::fn' \
    'other::inner::fn'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_lets_a_test_call_a_package_file_it_requires() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'require other/tests/assertions' \
    'function test_run() {' \
    '  other::assert_x' \
    '}'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

# bashunit replaces `::1::` in a test's name with a data provider's value.
function test_violations_ignores_data_provider_placeholders() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'function test_::1::_runs_with_::2::() {' \
    '  fixture::run' \
    '}'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_checks_test_files_one_by_one() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/a_test.sh \
    'require other' \
    'other::fn'
  __smoke_test::fixture_file "${dir}" tests/b_test.sh \
    'other::fn'

  assert_equals "${dir}/tests/b_test.sh: calls 'other::' without requiring it" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_reports_project_dir() {
  local dir output
  dir="$(__smoke_test::fixture_package '. "${PROJECT_DIR}/packages/x.sh"')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'cd "${PROJECT_DIR}"'

  output="$(__smoke_test::violations "${dir}")"

  assert_contains "${dir}/index.sh: reads PROJECT_DIR" "${output}"
  assert_contains "${dir}/tests/fixture_test.sh: reads PROJECT_DIR" "${output}"
}

function test_violations_does_not_report_a_longer_name_ending_in_project_dir() {
  local dir
  dir="$(__smoke_test::fixture_package 'echo "${MY_PROJECT_DIR}"')"

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_reports_a_require_path_with_dot_dot() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'require ../../other/tests/assertions'

  assert_equals \
    "${dir}/tests/fixture_test.sh: require '../../other/tests/assertions' leaves the package" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_reports_an_absolute_require_path() {
  local dir
  dir="$(__smoke_test::fixture_package 'require /opt/lib/x')"

  assert_equals "${dir}/index.sh: require '/opt/lib/x' leaves the package" \
    "$(__smoke_test::violations "${dir}")"
}

function test_violations_accepts_a_dot_slash_require_path() {
  local dir
  dir="$(__smoke_test::fixture_package 'fixture::run() { :; }')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'require ./assertions' \
    'fixture::assert_x'

  assert_empty "$(__smoke_test::violations "${dir}")"
}

function test_violations_names_the_file_of_each_problem() {
  local dir
  dir="$(__smoke_test::fixture_package 'other::fn')"
  __smoke_test::fixture_file "${dir}" tests/fixture_test.sh \
    'cd "${PROJECT_DIR}"'

  assert_equals "${dir}/index.sh: calls 'other::' without requiring it
${dir}/tests/fixture_test.sh: reads PROJECT_DIR" \
    "$(__smoke_test::violations "${dir}")"
}

function test_packages_stand_alone() {
  local dir
  while IFS= read -r dir; do
    assert_empty "$(__smoke_test::violations "${dir}")"
  done < <(__smoke_test::package_dirs)
}

function test_package_dirs_lists_every_package() {
  local dir; dir="$(bashunit::temp_dir)"
  mkdir -p "${dir}/packages/lib" "${dir}/packages/gadget"

  local output
  output="$(__smoke_test::package_dirs "${dir}")"

  assert_contains "${dir}/packages/lib/" "${output}"
  assert_contains "${dir}/packages/gadget/" "${output}"
}
