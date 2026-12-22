#!/usr/bin/env bash
set -euo pipefail

# No dirname: some child shells source this with a narrowed PATH.
__tests_src="${BASH_SOURCE[0]}"
[[ "${__tests_src}" == */* ]] || __tests_src="./${__tests_src}"
PROJECT_DIR="$(cd "${__tests_src%/*}/.." && pwd)"

# shellcheck source=/dev/null
. "${PROJECT_DIR}/core/cairn.sh"
# The official packages.
cairn::path::register "${PROJECT_DIR}/packages"
# For tests that start a child shell.
# shellcheck disable=SC2034 # read by the tests, through bashunit's allexport
TEST_BOOTSTRAP="${PROJECT_DIR}/tests/bootstrap.sh"
