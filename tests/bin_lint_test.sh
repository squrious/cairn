#!/usr/bin/env bash

BIN_LINT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/lint"

# Prints bin/lint's exit code, whatever its output.
function exit_code_of_bin_lint() {
  "${BIN_LINT}" "$@" >/dev/null 2>&1 && echo 0 || echo $?
}

function test_exits_0_on_a_clean_file() {
  local dir; dir="$(bashunit::temp_dir)"
  cat > "${dir}/clean.sh" <<'SCRIPT'
#!/usr/bin/env bash
echo "${1}"
SCRIPT

  assert_equals 0 "$(exit_code_of_bin_lint "${dir}/clean.sh")"
}

function test_exits_non_zero_on_a_file_with_warnings() {
  local dir; dir="$(bashunit::temp_dir)"
  cat > "${dir}/dirty.sh" <<'SCRIPT'
#!/usr/bin/env bash
echo $1
SCRIPT

  assert_equals 1 "$(exit_code_of_bin_lint "${dir}/dirty.sh")"
}

function test_default_file_list_holds_the_repo_shell_files() {
  local dir; dir="$(bashunit::temp_dir)"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/args"\n' "${dir}" > "${dir}/shellcheck"
  chmod +x "${dir}/shellcheck"

  PATH="${dir}:${PATH}" "${BIN_LINT}" >/dev/null 2>&1

  assert_contains "bin/test" "$(cat "${dir}/args")"
  assert_contains "core/cairn.sh" "$(cat "${dir}/args")"
}

function test_directory_argument_is_expanded_to_shell_files() {
  local dir; dir="$(bashunit::temp_dir)"
  local spy_dir; spy_dir="$(bashunit::temp_dir)"
  mkdir -p "${dir}/src/bin"
  touch "${dir}/src/index.sh" "${dir}/src/data.json" "${dir}/src/bin/tool"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/args"\n' "${spy_dir}" > "${spy_dir}/shellcheck"
  chmod +x "${spy_dir}/shellcheck"

  PATH="${spy_dir}:${PATH}" "${BIN_LINT}" "${dir}/src" >/dev/null 2>&1

  assert_contains "${dir}/src/index.sh" "$(cat "${spy_dir}/args")"
  assert_contains "${dir}/src/bin/tool" "$(cat "${spy_dir}/args")"
  assert_not_contains "data.json" "$(cat "${spy_dir}/args")"
}

function test_exits_0_when_a_directory_holds_no_shell_files() {
  local dir; dir="$(bashunit::temp_dir)"
  touch "${dir}/data.json"

  assert_equals 0 "$(exit_code_of_bin_lint "${dir}")"
}

function test_rejects_options() {
  assert_equals 2 "$(exit_code_of_bin_lint -f gcc)"
}
