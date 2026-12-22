#!/usr/bin/env bash
# Each example is installed the way its README says, into a temp folder, and
# run.

function __examples_test::root() { echo "$(dirname "${TEST_BOOTSTRAP}")/.."; }

# __examples_test::install <example folder name> [package]
#
# Prints the installed folder: the user's files from examples/<n>, plus the
# core in lib/. Tests have no network, so <package> goes where an install would
# put it, from this repo and as the single file a release holds.
function __examples_test::install() {
  local n="${1:?example}" package="${2:-}"
  local root; root="$(__examples_test::root)"
  local dir; dir="$(bashunit::temp_dir)"

  cp -R "${root}/examples/${n}/." "${dir}/"
  mkdir -p "${dir}/lib"
  cp "${root}/core/cairn.sh" "${dir}/lib/cairn.sh"
  if [[ -n "${package}" ]]; then
    mkdir "${dir}/cairn_packages"
    cp "${root}/packages/${package}/index.sh" "${dir}/cairn_packages/${package}.sh"
    cp "${dir}/cairn_packages.txt" "${dir}/cairn_packages/.installed"
  fi
  echo "${dir}"
}

# __examples_test::run <folder> [args…]
#
# Runs the example from another folder, the way a user would from a shell, so
# every example must work from anywhere.
function __examples_test::run() {
  local folder="${1:?folder}"
  shift
  (cd "$(bashunit::temp_dir)" && "${BASH}" "${folder}/hello.sh" "$@")
}

# __examples_test::readme_mismatches <readme> <root>
#
# A block counts when it follows a `<!-- file: <path> -->` line and the
# opening fence: it runs to the next line that is exactly three backticks.
# Prints each marked path whose block differs from the file, has no fence right
# after its marker or is never closed; returns 1 if any.
function __examples_test::readme_mismatches() {
  local readme="${1:?readme}" root="${2:?root}"
  local line path="" block="" state=outside found=0

  while IFS= read -r line || [[ -n "${line}" ]]; do
    case "${state}" in
      outside)
        if [[ "${line}" =~ ^'<!-- file: '(.+)' -->'$ ]]; then
          path="${BASH_REMATCH[1]}"
          state=marked
        fi
        ;;
      marked)
        if [[ "${line}" == '```'* ]]; then
          block=""
          state=inside
        else
          # A block that is never compared would let the README drift.
          echo "${path}"
          found=1
          state=outside
        fi
        ;;
      inside)
        if [[ "${line}" == '```' ]]; then
          if [[ ! -f "${root}/${path}" || "${block%$'\n'}" != "$(cat "${root}/${path}")" ]]; then
            echo "${path}"
            found=1
          fi
          state=outside
        else
          block+="${line}"$'\n'
        fi
        ;;
    esac
  done < "${readme}"

  # The file ended right after a marker or inside a block.
  if [[ "${state}" != outside ]]; then
    echo "${path}"
    found=1
  fi

  (( found == 0 ))
}

# The example, the package it installs, its arguments, then what it prints on
# stdout and on stderr.
function provider_example_runs() {
  bashunit::data_set "1-module" "" "" "Hello, world!" ""
  bashunit::data_set "1-module" "" "Cairn" "Hello, Cairn!" ""
  bashunit::data_set "2-own-package" "" "" "Hello, WORLD!" ""
  bashunit::data_set "2-own-package" "" "Cairn" "Hello, CAIRN!" ""
  bashunit::data_set "3-logging" "" "" "Hello, world!" "hello: info: done"
  bashunit::data_set "3-logging" "" "-v Cairn" "Hello, Cairn!" $'greet: debug: greeting Cairn\nhello: info: done'
  bashunit::data_set "4-fancy-logger" "fancy-logger" "" "Hello, world!" "[hello] [INFO] done"
}

# @data_provider provider_example_runs
function test_example_::1::_with_args_::3::() {
  local dir; dir="$(__examples_test::install "$1" ${2:+"$2"})"
  local -a args=()
  read -ra args <<< "$3"

  local out err status=0
  out="$(__examples_test::run "${dir}" "${args[@]}" 2>/dev/null)" || status=$?
  err="$(__examples_test::run "${dir}" "${args[@]}" 2>&1 >/dev/null)"

  assert_equals 0 "${status}"
  assert_equals "$4" "${out}"
  assert_equals "$5" "${err}"
}

function test_module_example_runs_through_a_relative_path() {
  local dir; dir="$(__examples_test::install 1-module)"

  local out
  out="$(cd "$(dirname "${dir}")" && "${BASH}" "./$(basename "${dir}")/hello.sh" 2>/dev/null)"

  assert_equals "Hello, world!" "${out}"
}

function test_fancy_logger_example_runs_with_the_package_folder() {
  local dir; dir="$(__examples_test::install 4-fancy-logger fancy-logger)"
  rm "${dir}/cairn_packages/fancy-logger.sh"
  cp -R "$(__examples_test::root)/packages/fancy-logger" "${dir}/cairn_packages/"

  assert_equals "[hello] [INFO] done" "$(__examples_test::run "${dir}" 2>&1 >/dev/null)"
}

function test_doc_blocks_match_their_files() {
  local root; root="$(__examples_test::root)"
  local doc
  for doc in "${root}/README.md" "${root}"/docs/*.md; do
    assert_empty "$(__examples_test::readme_mismatches "${doc}" "${root}")"
  done

  # Without markers the check above would pass on nothing.
  assert_equals 6 "$(cat "${root}/README.md" "${root}"/docs/*.md | grep -c '^<!-- file: ')"
}

function test_readme_block_check_catches_a_difference() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'one\ntwo\n' > "${dir}/a.txt"
  {
    echo '<!-- file: a.txt -->'
    echo '```'
    printf 'one\nTWO\n'
    echo '```'
  } > "${dir}/README.md"

  local out code=0
  out="$(__examples_test::readme_mismatches "${dir}/README.md" "${dir}")" || code=$?

  assert_equals "a.txt" "${out}"
  assert_equals 1 "${code}"
}

function test_readme_block_check_catches_a_marker_without_a_fence() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'one\n' > "${dir}/a.txt"
  {
    echo '<!-- file: a.txt -->'
    echo
    echo '```'
    echo one
    echo '```'
  } > "${dir}/README.md"

  local out code=0
  out="$(__examples_test::readme_mismatches "${dir}/README.md" "${dir}")" || code=$?

  assert_equals "a.txt" "${out}"
  assert_equals 1 "${code}"
}

function test_readme_block_check_catches_a_block_never_closed() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'one\n' > "${dir}/a.txt"
  {
    echo '<!-- file: a.txt -->'
    echo '```'
    echo one
  } > "${dir}/README.md"

  local out code=0
  out="$(__examples_test::readme_mismatches "${dir}/README.md" "${dir}")" || code=$?

  assert_equals "a.txt" "${out}"
  assert_equals 1 "${code}"
}

function test_readme_block_check_catches_a_marker_at_the_end_of_the_file() {
  local dir; dir="$(bashunit::temp_dir)"
  printf 'one\n' > "${dir}/a.txt"
  echo '<!-- file: a.txt -->' > "${dir}/README.md"

  local out code=0
  out="$(__examples_test::readme_mismatches "${dir}/README.md" "${dir}")" || code=$?

  assert_equals "a.txt" "${out}"
  assert_equals 1 "${code}"
}
