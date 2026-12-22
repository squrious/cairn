#!/usr/bin/env bash

function provider_valid_versions() {
  bashunit::data_set "0.0.0"
  bashunit::data_set "1.10.3"
  bashunit::data_set "10.0.20"
}

# @data_provider provider_valid_versions
function test_is_valid_accepts_::1::() {
  local status=0
  cairn::semver::is_valid "$1" || status=$?

  assert_equals 0 "${status}"
}

function provider_invalid_versions() {
  bashunit::data_set ""
  bashunit::data_set "1.2"
  bashunit::data_set "1.2.3.4"
  bashunit::data_set "v1.2.3"
  bashunit::data_set "1.02.3"
  bashunit::data_set "1.2.3-rc1"
  bashunit::data_set " 1.2.3"
}

# @data_provider provider_invalid_versions
function test_is_valid_refuses_::1::() {
  local status=0
  cairn::semver::is_valid "$1" || status=$?

  assert_equals 1 "${status}"
}

function provider_older_versions() {
  bashunit::data_set "1.10.2" "1.10.3"
  bashunit::data_set "1.9.9" "1.10.0"
  bashunit::data_set "0.99.99" "1.0.0"
  bashunit::data_set "4.9.0" "4.47.1"
}

# @data_provider provider_older_versions
function test_::1::_is_older_than_::2::() {
  local status=0
  cairn::semver::is_older "$1" "$2" || status=$?

  assert_equals 0 "${status}"
}

function provider_not_older_versions() {
  bashunit::data_set "1.10.3" "1.10.3"
  bashunit::data_set "1.10.4" "1.10.3"
  bashunit::data_set "1.11.0" "1.10.9"
  bashunit::data_set "4.47.1" "4.9.0"
}

# @data_provider provider_not_older_versions
function test_::1::_is_not_older_than_::2::() {
  local status=0
  cairn::semver::is_older "$1" "$2" || status=$?

  assert_equals 1 "${status}"
}

function provider_invalid_pairs() {
  bashunit::data_set "v4.47.1" "4.47.1" "v4.47.1"
  bashunit::data_set "4.47.1" "4.047.1" "4.047.1"
  bashunit::data_set "4.47.1" "" ""
}

# Otherwise an `if` would take a typo for "not older".
# @data_provider provider_invalid_pairs
function test_is_older_returns_2_for_::1::_and_::2::() {
  local output status=0
  output="$(cairn::semver::is_older "$1" "$2" 2>&1)" || status=$?

  assert_equals 2 "${status}"
  assert_equals "cairn: error: '$3' is not a version: expected MAJOR.MINOR.PATCH" "${output}"
}
