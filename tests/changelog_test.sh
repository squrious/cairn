#!/usr/bin/env bash

CHANGELOG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/CHANGELOG.md"

# Prints one line per way a changelog contradicts the core's version, so a
# failure names every problem at once. A release half done (version bumped,
# changelog forgotten, or the reverse) is what this catches.
function __changelog_test::problems() {
  local version="${1:?version}" changelog="${2:?changelog}"

  local line released=()
  local dated='^## \[[0-9]+\.[0-9]+\.[0-9]+\] - [0-9]{4}-[0-9]{2}-[0-9]{2}$'
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ "${line}" =~ ^##\ \[([0-9][^]]*)\] ]] || continue
    released+=("${BASH_REMATCH[1]}")
    [[ "${line}" =~ ${dated} ]] || echo "release section is not '## [x.y.z] - YYYY-MM-DD': ${line}"
  done < "${changelog}"

  grep -qx '## \[Unreleased\]' "${changelog}" || echo "no '## [Unreleased]' section"

  [[ "${released[0]:-0.0.0}" == "${version}" ]] ||
    echo "version ${version} is not the latest release section: ${released[0]:-none}"
}

# Writes a changelog with an Unreleased section and one section per argument.
function __changelog_test::fixture() {
  local file; file="$(bashunit::temp_dir)/CHANGELOG.md"
  {
    printf '# Changelog\n\n## [Unreleased]\n\n'
    local section
    for section in "$@"; do
      printf '## %s\n\n' "${section}"
    done
  } > "${file}"
  echo "${file}"
}

function test_the_real_version_matches_the_real_changelog() {
  assert_empty "$(__changelog_test::problems "$(cairn::version)" "${CHANGELOG}")"
}

function test_a_changelog_without_an_unreleased_section_is_reported() {
  local file; file="$(bashunit::temp_dir)/CHANGELOG.md"
  printf '# Changelog\n\n## [0.1.0] - 2027-01-15\n' > "${file}"

  assert_equals "no '## [Unreleased]' section" "$(__changelog_test::problems 0.1.0 "${file}")"
}

function test_the_version_is_the_latest_release() {
  local file; file="$(__changelog_test::fixture '[0.10.0] - 2027-02-15' '[0.9.0] - 2027-01-15')"

  assert_empty "$(__changelog_test::problems 0.10.0 "${file}")"
}

function provider_mismatched_versions() {
  bashunit::data_set "0.9.0"
  bashunit::data_set "0.11.0"
}

# @data_provider provider_mismatched_versions
function test_the_version_::1::_is_not_the_latest_release() {
  local file; file="$(__changelog_test::fixture '[0.10.0] - 2027-02-15' '[0.9.0] - 2027-01-15')"

  assert_equals "version $1 is not the latest release section: 0.10.0" \
    "$(__changelog_test::problems "$1" "${file}")"
}

function test_the_version_is_0_0_0_before_the_first_release() {
  assert_empty "$(__changelog_test::problems 0.0.0 "$(__changelog_test::fixture)")"
}

function test_a_version_without_any_release_section_is_reported() {
  assert_equals "version 0.1.0 is not the latest release section: none" \
    "$(__changelog_test::problems 0.1.0 "$(__changelog_test::fixture)")"
}

function test_release_sections_are_dated() {
  assert_equals "release section is not '## [x.y.z] - YYYY-MM-DD': ## [0.1.0]" \
    "$(__changelog_test::problems 0.1.0 "$(__changelog_test::fixture '[0.1.0]')")"
}
