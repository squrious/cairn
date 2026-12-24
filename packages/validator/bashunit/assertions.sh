#!/usr/bin/env bash

# Bashunit assertions on what `validator::validate_node` prints, for the tests of
# any package. Not in tests/, which holds only what the package's own tests need.

require validator

# validator::assert_valid_yaml <yaml>
#
# Passes when the text parses as YAML.
function validator::assert_valid_yaml() {
  local yaml="${1}"

  if ! echo "${yaml}" | yq -p yaml '.' > /dev/null; then
    bashunit::fail "Invalid YAML: ${yaml}"
    return
  fi

  bashunit::assertion_passed
}

# validator::assert_errors_contains <errors> <path> [message]
#
# Passes when the errors hold one at the path, with the message if given.
function validator::assert_errors_contains() {
  local yaml="${1}"
  local path="${2}"
  local message="${3}"

  validator::assert_valid_yaml "${yaml}"

  local has_path
  has_path="$(echo "${yaml}" | path="${path}" yq 'filter(.path == strenv(path)) | length > 0')"

  if [[ "${has_path}" == "false" ]]; then
    bashunit::assertion_failed "errors to contain entry with path '${path}'" "$(printf "\n%s" "${yaml}")" "Actual"

    return
  fi

  if [[ -n "${message}" ]]; then
    local violation
    while IFS= read -r violation; do
      local violation_message
      violation_message="$(echo "${violation}" | yq '.message')"
      [[ "${violation_message}" == "${message}" ]] && {
        bashunit::assertion_passed
        return
      }
    done < <(echo "${yaml}" | path="${path}" yq -o json -I=0 'filter(.path == strenv(path)) | .[]')

    bashunit::assertion_failed "errors at path '${path}' to have message '${message}'" "$(printf "\n%s" "${yaml}")" "Actual"

    return
  fi

  bashunit::assertion_passed
}

# validator::assert_validation_errors <data> <schema> [expected]
#
# Validates the data and compares all the errors, one `<path>: <message>` line
# each, in order. Without `expected`, the data must be valid.
function validator::assert_validation_errors() {
  local errors
  # Otherwise a validation that can't run would pass for valid data.
  errors="$(validator::validate_node "${1}" "${2}")" || {
    bashunit::assertion_failed "the validation to run" "an error, logged above" "but got"

    return
  }

  assert_same "${3:-}" "$(yq '.[] | .path + ": " + .message' <<< "${errors}")"
}
