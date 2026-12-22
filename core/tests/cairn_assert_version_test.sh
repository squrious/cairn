#!/usr/bin/env bash

function provider_accepted_versions() {
  bashunit::data_set "1.10.3" "1.10.3"
  bashunit::data_set "1.10.3" "1.10.2"
  bashunit::data_set "1.10.3" "1.9.9"
  bashunit::data_set "1.10.3" "0.99.99"
}

# @data_provider provider_accepted_versions
function test_core_::1::_satisfies_::2::() {
  local output status=0

  output="$(__CAIRN_VERSION="$1"; cairn::assert_version "$2" 2>&1)" || status=$?

  assert_equals 0 "${status}"
  assert_empty "${output}"
}

function provider_newer_versions() {
  bashunit::data_set "1.10.3" "1.10.4"
  bashunit::data_set "1.10.3" "1.11.0"
  bashunit::data_set "1.10.3" "2.0.0"
  bashunit::data_set "0.9.9" "0.10.0"
}

# @data_provider provider_newer_versions
function test_core_::1::_exits_when_::2::_is_needed() {
  local output status=0

  output="$( (__CAIRN_VERSION="$1"; cairn::assert_version "$2"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_equals "cairn: error: cairn $1 is too old: $2 or later is needed" "${output}"
}

function provider_malformed_versions() {
  bashunit::data_set ""
  bashunit::data_set "1.2"
  bashunit::data_set "v1.2.3"
  bashunit::data_set "1.02.3"
  bashunit::data_set "1.2.3-rc1"
}

# @data_provider provider_malformed_versions
function test_exits_for_the_malformed_version_::1::() {
  local output status=0

  output="$( (cairn::assert_version "$1"; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_equals "cairn: error: '$1' is not a version: expected MAJOR.MINOR.PATCH" "${output}"
}

function test_exits_without_a_version() {
  local output status=0

  output="$( (cairn::assert_version; echo after) 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_equals "cairn: error: cairn::assert_version takes one version, got 0" "${output}"
}
