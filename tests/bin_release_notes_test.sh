#!/usr/bin/env bash

BIN_RELEASE_NOTES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/release-notes"

function set_up() {
  REPO="$(bashunit::temp_dir)"
  mkdir "${REPO}/bin"
  cp "${BIN_RELEASE_NOTES}" "${REPO}/bin/"
  cat > "${REPO}/CHANGELOG.md" <<'CHANGELOG'
# Changelog

## [Unreleased]

## [0.10.0] - 2027-02-15

### Added
- Core: ten, on
  two lines.

### Fixed
- Core: a fix.

## [0.1.0] - 2027-01-15

### Added
- Core: one.

## [0.0.1] - 2027-01-01

### Added

[Unreleased]: https://example.com/compare/v0.10.0...HEAD
[0.10.0]: https://example.com/releases/tag/v0.10.0
CHANGELOG
}

function test_prints_the_section_of_a_version() {
  local expected=$'### Added\n- Core: ten, on\n  two lines.\n\n### Fixed\n- Core: a fix.'

  assert_equals "${expected}" "$("${REPO}/bin/release-notes" 0.10.0)"
}

function test_a_version_does_not_match_a_longer_one() {
  assert_equals $'### Added\n- Core: one.' "$("${REPO}/bin/release-notes" 0.1.0)"
}

function provider_sections_without_entries() {
  bashunit::data_set "Unreleased"
  bashunit::data_set "0.0.1"
  bashunit::data_set "0.2.0"
}

# @data_provider provider_sections_without_entries
function test_the_section_::1::_has_no_entries() {
  local output status=0
  output="$("${REPO}/bin/release-notes" "$1" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_equals "bin/release-notes: no entries under '## [$1]' in CHANGELOG.md" "${output}"
}

function test_needs_a_version() {
  local output status=0
  output="$("${REPO}/bin/release-notes" 2>&1)" || status=$?

  assert_equals 2 "${status}"
  assert_contains "usage: bin/release-notes" "${output}"
}
