#!/usr/bin/env bash

# Not named *_test.sh on purpose: bin_test_test.sh runs it explicitly, the
# normal discovery skips it.
function test_fixture() {
  assert_match_snapshot "fixture"
}
