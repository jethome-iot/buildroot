# Changelog

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Plan 0001: fork maintenance — the `<tag>-jethome` branch scheme, the transfer of the JetHome
  series onto new upstream tags, the regular upstream check, the move of
  `buildroot-recovery-build` onto the fork.
- `CLAUDE.md` and `AGENTS.md`: repository rules for agents.
- `scripts/br-rebase.sh`: upstream tag verification (exact ref, object, name, signature in a
  temporary keyring from `keys/`, 7-day age gate from the tag date and the first-seen mark
  `upstream-seen/<tag>`), source selection, transfer of the series manifest, `pin` of immutable
  `<tag>-jethome-<N>` tags.
- `scripts/upstream-check.sh` and the `upstream-check` workflow: daily reconciliation of pin tags
  and transfer of the series onto new upstream tags with a pull request or an issue.
- `tracking.conf`, `known-tags`, `keys/` (keys of Arnout Vandecappelle and Peter Korsgaard), CI
  `ci.yml` with `make check`, tests on a fixture.

### Fixed

- `upstream-check` installs `python3-flake8` and `python3-magic`: upstream `utils/check-package`
  failed on the self-hosted runner with `ModuleNotFoundError: flake8`.
- `check-package` runs with `/usr/bin` first in `PATH`, the interpreter whose Debian packages the
  workflow installs.

### Changed

- A manual `upstream-check` run for a tag with only open transfer pull requests redoes the
  transfer and refreshes the pull request and its check-package status.
