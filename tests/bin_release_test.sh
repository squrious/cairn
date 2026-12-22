#!/usr/bin/env bash
# @tags integration
# bin/release runs in a temp repo: the real scripts and core, set to 0.1.0, with
# a fake bin/test and bin/lint. It needs the real git.

RELEASE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

function set_up() {
  # No host setting (identity, signing, hooks) may change the result.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

  REPO="$(bashunit::temp_dir)"
  mkdir "${REPO}/bin" "${REPO}/core"
  cp "${RELEASE_ROOT}/bin/release" "${RELEASE_ROOT}/bin/release-notes" "${REPO}/bin/"
  __bin_release_test::set_version 0.1.0
  __bin_release_test::fake test 0
  __bin_release_test::fake lint 0
  __bin_release_test::write_changelog "- Core: new."

  git -C "${REPO}" init -q -b main
  __bin_release_test::commit
}

function __bin_release_test::commit() {
  git -C "${REPO}" add -A
  git -C "${REPO}" commit -q -m "chore: fixture"
  FIXTURE_HEAD="$(git -C "${REPO}" rev-parse HEAD)"
}

function __bin_release_test::set_version() {
  local core; core="$(<"${RELEASE_ROOT}/core/cairn.sh")"
  local old new
  old="\"$(cairn::version)\"" new="\"$1\""
  printf '%s\n' "${core/"${old}"/${new}}" > "${REPO}/core/cairn.sh"
}

# A fake bin/<name> prints the core's version it sees, then exits <status>.
function __bin_release_test::fake() {
  # shellcheck disable=SC2016 # expanded by the fake
  printf '#!/usr/bin/env bash\necho "%s sees $(. core/cairn.sh; cairn::version)"\nexit %s\n' \
    "$1" "$2" > "${REPO}/bin/$1"
  chmod +x "${REPO}/bin/$1"
}

function __bin_release_test::write_changelog() {
  cat > "${REPO}/CHANGELOG.md" <<CHANGELOG
# Changelog

## [Unreleased]

### Added
$1

## [0.1.0] - 2027-01-15

### Added
- Core: first.

[Unreleased]: https://example.com/cairn/compare/v0.1.0...HEAD
[0.1.0]: https://example.com/cairn/releases/tag/v0.1.0
CHANGELOG
}

function __bin_release_test::assert_refused() {
  local message="$1" version="${2:-0.2.0}" output status=0
  output="$("${REPO}/bin/release" "${version}" 2>&1)" || status=$?

  assert_equals 1 "${status}"
  assert_contains "${message}" "${output}"
  assert_equals "${FIXTURE_HEAD}" "$(git -C "${REPO}" rev-parse HEAD)"
  assert_empty "$(git -C "${REPO}" tag --list v0.2.0)"
}

function test_commits_the_version_and_the_changelog() {
  "${REPO}/bin/release" 0.2.0 >/dev/null 2>&1

  local today; printf -v today '%(%F)T' -1
  assert_contains '__CAIRN_VERSION="0.2.0"' "$(cat "${REPO}/core/cairn.sh")"
  assert_equals "# Changelog

## [Unreleased]

## [0.2.0] - ${today}

### Added
- Core: new.

## [0.1.0] - 2027-01-15

### Added
- Core: first.

[Unreleased]: https://example.com/cairn/compare/v0.2.0...HEAD
[0.2.0]: https://example.com/cairn/releases/tag/v0.2.0
[0.1.0]: https://example.com/cairn/releases/tag/v0.1.0" "$(cat "${REPO}/CHANGELOG.md")"
  assert_equals "chore(release): 0.2.0" "$(git -C "${REPO}" log -1 --format=%s)"
  assert_equals $'CHANGELOG.md\ncore/cairn.sh' "$(git -C "${REPO}" diff --name-only HEAD~1)"
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}

# Writes packages/<path> with the given lines.
function __bin_release_test::write_package_file() {
  mkdir -p "$(dirname "${REPO}/packages/$1")"
  printf '%s\n' "${@:2}" > "${REPO}/packages/$1"
}

function test_bumps_the_marked_core_requirements() {
  __bin_release_test::write_package_file new/index.sh "log::channel new" \
    "cairn::assert_version 0.1.0 # @next-release" "require other"
  __bin_release_test::write_package_file bumped/index.sh \
    "cairn::assert_version 0.0.1 # @next-release"
  __bin_release_test::write_package_file kept/index.sh "cairn::assert_version 0.0.1"
  __bin_release_test::commit

  "${REPO}/bin/release" 0.2.0 >/dev/null 2>&1

  assert_equals $'log::channel new\ncairn::assert_version 0.2.0\nrequire other' \
    "$(cat "${REPO}/packages/new/index.sh")"
  assert_equals "cairn::assert_version 0.2.0" "$(cat "${REPO}/packages/bumped/index.sh")"
  assert_equals "cairn::assert_version 0.0.1" "$(cat "${REPO}/packages/kept/index.sh")"
  assert_equals $'CHANGELOG.md\ncore/cairn.sh\npackages/bumped/index.sh\npackages/new/index.sh' \
    "$(git -C "${REPO}" diff --name-only HEAD~1)"
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}

function provider_unbumpable_markers() {
  bashunit::data_set "a/index.sh" "# @next-release"
  bashunit::data_set "a/index.sh" "cairn::assert_version 0.1.0  # @next-release"
  bashunit::data_set "a/index.sh" "cairn::assert_version 0.01.0 # @next-release"
  bashunit::data_set "a/index.sh" "require other # @next-release"
  bashunit::data_set "a/module.sh" "cairn::assert_version 0.1.0 # @next-release"
}

# @data_provider provider_unbumpable_markers
function test_refuses_the_marker_in_::1::_line_::2::() {
  __bin_release_test::write_package_file b/index.sh "cairn::assert_version 0.1.0 # @next-release"
  __bin_release_test::write_package_file "$1" "$2"
  __bin_release_test::commit

  __bin_release_test::assert_refused "packages/$1:1:$2"
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}

function test_a_failing_check_leaves_the_packages_unchanged() {
  __bin_release_test::write_package_file a/index.sh "cairn::assert_version 0.1.0 # @next-release"
  __bin_release_test::fake test 1
  __bin_release_test::commit

  __bin_release_test::assert_refused "test sees 0.2.0"
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}

function test_tags_the_release_commit() {
  "${REPO}/bin/release" 0.2.0 >/dev/null 2>&1

  assert_equals "tag" "$(git -C "${REPO}" cat-file -t v0.2.0)"
  assert_equals "$(git -C "${REPO}" rev-parse HEAD)" "$(git -C "${REPO}" rev-parse 'v0.2.0^{commit}')"
}

function test_checks_the_files_it_commits() {
  local output; output="$("${REPO}/bin/release" 0.2.0 2>&1)"

  assert_contains "test sees 0.2.0" "${output}"
  assert_contains "lint sees 0.2.0" "${output}"
}

function test_prints_how_to_publish_and_undo() {
  local output; output="$("${REPO}/bin/release" 0.2.0 2>&1)"

  assert_contains "git push --atomic origin main v0.2.0" "${output}"
  assert_contains "git tag -d v0.2.0 && git reset --hard HEAD~1" "${output}"
}

function test_runs_from_another_folder() {
  (cd "$(bashunit::temp_dir)" && "${REPO}/bin/release" 0.2.0 >/dev/null 2>&1)

  assert_equals "chore(release): 0.2.0" "$(git -C "${REPO}" log -1 --format=%s)"
}

function provider_malformed_versions() {
  bashunit::data_set ""
  bashunit::data_set "0.2"
  bashunit::data_set "v0.2.0"
  bashunit::data_set "0.2.0-rc1"
  bashunit::data_set "0.02.0"
}

# @data_provider provider_malformed_versions
function test_rejects_the_malformed_version_::1::() {
  local output status=0
  output="$("${REPO}/bin/release" "$1" 2>&1)" || status=$?

  assert_equals 2 "${status}"
  assert_contains "usage: bin/release <x.y.z>" "${output}"
}

function provider_version_orders() {
  bashunit::data_set "0.1.0" "0.1.0" "refused"
  bashunit::data_set "0.1.0" "0.0.9" "refused"
  bashunit::data_set "0.10.0" "0.9.0" "refused"
  bashunit::data_set "1.0.0" "0.9.9" "refused"
  bashunit::data_set "0.1.0" "0.1.1" "accepted"
  bashunit::data_set "0.9.0" "0.10.0" "accepted"
  bashunit::data_set "0.9.9" "1.0.0" "accepted"
}

# @data_provider provider_version_orders
function test_after_::1::_the_version_::2::_is_::3::() {
  __bin_release_test::set_version "$1"
  git -C "${REPO}" commit -qam "chore: start from $1" --allow-empty

  local output status=0
  output="$("${REPO}/bin/release" "$2" 2>&1)" || status=$?

  if [[ "$3" == accepted ]]; then
    assert_equals 0 "${status}"
  else
    assert_equals 1 "${status}"
    assert_contains "$2 is not newer than $1" "${output}"
  fi
}

function test_refuses_uncommitted_changes() {
  touch "${REPO}/untracked"

  __bin_release_test::assert_refused "uncommitted changes"
}

function test_refuses_another_branch() {
  git -C "${REPO}" checkout -q -b feature

  __bin_release_test::assert_refused "not on main"
}

function test_refuses_an_existing_tag() {
  git -C "${REPO}" tag v0.3.0

  __bin_release_test::assert_refused "tag v0.3.0 already exists" 0.3.0
}

function test_refuses_a_changelog_without_entries() {
  __bin_release_test::write_changelog ""
  __bin_release_test::commit

  __bin_release_test::assert_refused "no entries under '## [Unreleased]'"
}

function test_refuses_a_changelog_without_its_unreleased_link() {
  grep -v '^\[Unreleased\]: ' "${REPO}/CHANGELOG.md" > "${REPO}/new"
  mv "${REPO}/new" "${REPO}/CHANGELOG.md"
  __bin_release_test::commit

  __bin_release_test::assert_refused "no '[Unreleased]: "
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}

function provider_checks() {
  bashunit::data_set "test"
  bashunit::data_set "lint"
}

# @data_provider provider_checks
function test_a_failing_bin_::1::_leaves_the_repo_unchanged() {
  __bin_release_test::fake "$1" 1
  __bin_release_test::commit

  __bin_release_test::assert_refused "$1 sees 0.2.0"
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}

function test_a_failing_commit_leaves_the_repo_unchanged() {
  printf '#!/bin/sh\nexit 1\n' > "${REPO}/.git/hooks/pre-commit"
  chmod +x "${REPO}/.git/hooks/pre-commit"

  __bin_release_test::assert_refused ""
  assert_empty "$(git -C "${REPO}" status --porcelain)"
}
