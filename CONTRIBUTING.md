# Development guidelines

Rules for working on Cairn.

## Working rules

These apply to every change.

- **Comments explain why.** Comment only what code reading doesn't make
  obvious, and keep it short. A public function has a docblock: its usage
  line, then what it does, returns and when it exits.
- **Keep it simple.** Choose the simplest pragmatic solution that meets the
  need. No speculative features or abstractions.
- **Say why.** A choice that isn't obvious comes with its reason, in the
  commit message or next to the code or rule it explains.
- **Everything is unit tested.** Tests never rely on anything outside the repo
  and the tools mise pins: no network, no root. Never ship a feature that
  can't be tested. If that rule conflicts with a goal, agree on it in the
  review first and list the exception in this file, with its reason. The
  exceptions:
  - the GitHub workflows, which only run on GitHub. Keep their logic in tested
    `bin/` scripts;
  - the integration tests (see [Tests](#tests)), which use the host's `curl`,
    `tar` and `git`: mise doesn't pin them, and every supported system has them.
    They download `file://` URLs; `https://` is only tested with a mocked
    `curl`.

## Principles

- **The core is pure Bash and one file**, so installing it is copying one
  file. Loading `core/cairn.sh` and calling its functions need no external
  command, except `cairn::packages::install`, which downloads. Anything else
  that needs one is a package. If it grows too big, split the sources and add a
  build step that still produces one file.
- **The core and the official packages follow
  [docs/writing-packages.md](docs/writing-packages.md)**: loading only defines,
  functions return 1 on failure, a package finds its files from its own
  location. The core's `require`, `cairn::require`, `cairn::path::register`,
  `cairn::assert_bin` and `cairn::assert_version` exit instead, and their
  docblocks say so: after a missing file or command, nothing is runnable.
- **Write every package as if published alone.** Its README, code and tests
  rely only on the core and the packages it `require`s.

## Naming

| What | Convention | Example |
|------|------------|---------|
| Public function | `namespace::function`, lowercase | `log::error`, `fancy_logger::colors` |
| Feature of the core | Its own level under `cairn::`, two levels at most | `cairn::path::register` |
| Private function | `__namespace::function` | `__fancy_logger::use_colors` |
| Package name | Lowercase letters, digits and `-` | `fancy-logger` |
| Namespace | The package name, `-` replaced by `_` | `fancy_logger::` |
| Reserved global (core) | `__CAIRN_<SECTION>_*`, uppercase | `__CAIRN_LOG_CHANNEL_NUMBERS` |
| Reserved global (package) | `__<NAMESPACE>_*`, uppercase | `__FANCY_LOGGER_PALETTE` |

The core's namespaces are `log` and `cairn`. `require`, an alias of
`cairn::require`, is its only function without one. The core rejects packages
named `log`, `cairn` or `require`.

A `<SECTION>` is a part of `core/cairn.sh`, not a namespace: `LOG`, or
`REQUIRE` for the loader's globals.

Each package module calls `log::channel <package name>` once, at its top. A
function that needs another channel sets `local LOG_CHANNEL=…` on a line of its
own, under `# shellcheck disable=SC2034 # read by log::log`.

`tests/smoke_test.sh` reads every package's files and fails when one calls a
namespace it doesn't `require`, reads the test bootstrap's `PROJECT_DIR`, or
`require`s an absolute path or one with a `..` segment. Only `tests/` and
`bashunit/` may call `bashunit::`.

## Tests

- The core and every package have bashunit tests under their own `tests/`.
  Assertions that other packages' tests load go in the package's `bashunit/`:
  a release leaves `tests/` out of a package's archive.
- Run `bin/test` (all) or `bin/test <path>…`. A bare package name stands for
  `packages/<name>/tests`, and `core` for `core/tests`.
- A test file that needs a real command of the host, such as `curl`, `tar`,
  `sha256sum` or `git`, is an integration test: it has `# @tags integration` on
  its second line. Every other file mocks them. A file is one or the other, and
  a new behavior is unit tested first; an integration test checks that the real
  commands accept what we ask. `bin/test --exclude-tag integration` runs the
  unit tests, `bin/test --tag integration` the others, and CI runs both.
- `bin/test` passes only `PATH`, `HOME`, `TERM` and `TMPDIR` to the suite: a
  test that needs a variable sets it itself.
- A test that starts a child shell sources `${TEST_BOOTSTRAP}` there.
- A bug fix starts with a test that fails.
- Cases that share one test body use a
  [data provider](https://bashunit.com/data-providers): a `provider_<what>`
  function of literal `bashunit::data_set` lines, `# @data_provider
  provider_<what>` right above the test function (bashunit looks only two
  lines up), and `::1::`, `::2::`… in the test's name so each row's result
  line shows its values.
- A code block right after a `<!-- file: <path> -->` line, in `README.md` or
  `docs/`, must match that file: `tests/examples_test.sh` checks it, and
  installs and runs each folder of `examples/` the way its README says, without
  the network.
- A test mocks a command by defining a function of the same name. A test for
  a missing binary sets its own `PATH` (an empty temp directory, or one with
  fake scripts): a copy elsewhere on the host's `PATH` would still be found.

## Tooling

Dev tools (`shellcheck`, `bashunit`, and `yq` for the validator's tests) are
pinned with [mise](https://mise.jdx.dev/) in `mise.toml`: run
`mise trust && mise install` once per checkout.

Run `bin/lint [path…]` (shellcheck) on the files you change; every shell file
must stay clean. To try another version of a tool for one run:

```bash
mise exec shellcheck@0.10.0 -- bin/lint
```

CI runs the lint, and the tests on Bash 4.4 and on the latest Ubuntu Bash. The
tests on macOS are a workflow of their own, which doesn't block a release:
GitHub often has no macOS runner to give. When it fails, check whether a test
did.

## Git

Conventional Commits, with the package name (or `core`) as the scope:
`fix(fancy-logger): keep the message uncolored`.

A change that users can see (a new function, a changed behavior, a fix) adds
its line to `CHANGELOG.md`, under `[Unreleased]`, in the commit that makes the
change.

## Versioning and releases

The core and the official packages (`fancy-logger`, `validator`) share one
[semver](https://semver.org/) version, tagged `v<version>`: `fancy-logger`
depends on the arguments of `log::format`, so one tag catches a change that
breaks it. The public API is everything not prefixed with `__`. While the major
version is 0, the API may change between minor versions.

`__CAIRN_VERSION`, in `core/cairn.sh`, is the latest release's version: only a
release commit changes it.

An official package that starts to need an unreleased change of the core can't
name the release that will have it: its number is chosen when releasing, and
the core says the previous one until then. Its `index.sh` marks its core
requirement instead, with the latest release's version:

```bash
cairn::assert_version 0.2.0 # @next-release
```

The check runs as written until the release, which rewrites the line to
`cairn::assert_version <new version>`. A marker anywhere else under `packages/`
stops the release.

`CHANGELOG.md` follows [Keep a Changelog](https://keepachangelog.com/).
Entries name the package (`fancy-logger: …`) or `Core: …`.
`tests/changelog_test.sh` fails when the version isn't the changelog's latest
release.

Only the user releases, never an agent. On an up-to-date `main` whose CI
passed:

1. `bin/release 0.2.0` sets the version, dates the changelog, bumps the
   marked core requirements, runs the tests and the lint, commits and tags.
2. Check the commit (`git show`), then
   `git push --atomic origin main v0.2.0`.

The tag starts `.github/workflows/release.yml`: it runs the CI, then publishes
the release with its changelog section, `cairn.sh`, `fancy-logger.sh` and
`validator.tar.gz`, the files the install URLs download. `bin/package-archive`
builds a package's archive from the tagged commit. If the CI fails, nothing is published: fix it
on `main` and move the tag there.

Working with a coding agent? [AGENTS.md](AGENTS.md) adds the rules it follows.
