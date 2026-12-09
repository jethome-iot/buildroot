# CLAUDE.md

Instructions for Claude Code and other agents in this repository. `AGENTS.md` is a short copy of
the red lines.

## What this is

`jethome-iot/buildroot` is Buildroot with JetHome commits for JetHub devices. It is not a GitHub
fork: upstream is `https://gitlab.com/buildroot.org/buildroot.git` (mirror
`https://github.com/buildroot/buildroot`). The branch scheme, the transfer of commits and the
regular upstream check are described in `docs/plans/0001-fork-maintenance.md`.

## Branches and tags

- `jethome` is the default branch and has no history in common with Buildroot: tools
  (`scripts/`, `.github/workflows/`), `docs/`, these rules. GitHub runs scheduled workflows only
  from here.
- `<tag>-jethome` (`2026.02.3-jethome`) is an upstream tag with the JetHome commits linearly on
  top; the JetHome series is `<tag>..<tag>-jethome`. A new upstream tag gets a new branch; an
  existing branch is never moved to another tag.
- The JetHome series is kept as a patch queue: editing a commit of the series rewrites the branch
  and is published with `git push --force-with-lease`; no fix-up commits on top of the series.
- `<tag>-jethome-<N>` is an annotated tag on the tip of `<tag>-jethome` after every merged pull
  request and every edit of the series; `N` starts at 1, without leading zeros. These tags are
  never moved or deleted: consumers pin their commits.
- `upstream-seen/<tag>` marks when the bot first saw an upstream tag, with the bot's own date; the
  7-day age gate counts from it. The marks are never moved or deleted.
- The old branches `2022.08.x-jethome` … `2026.02.x-jethome`, the upstream copies `2022.08.x`,
  `2023.05.x`, `2023.11.x` and `task/57-…` are neither changed nor deleted.

## Layout and commands

- `scripts/br-rebase.sh` transfers the series; it runs in a Buildroot work repository with the
  remotes `origin` (the fork) and `upstream`: `verify-tag <tag>`, `mark-seen <tag>`,
  `rebase <tag>`, `pin <tag> [--draft <file>] [--expect <sha>] [--push]`, `source`, `manifest`,
  `fetch-pins`, `check-gpg-status`. A manual edit of the series is accepted with
  `verify-tag <tag>`, then `pin <tag> --push` (with `--draft` when both the content and the
  subject of a patch changed, or when a patch is marked `superseded`).
- `scripts/upstream-check.sh` is the daily check: reconciliation of pin tags, first-seen marks,
  candidates, transfer, pull requests and issues; `BR_DRY_RUN=1` runs without pushes and GitHub
  writes. The `upstream-check` workflow runs it (`workflow_dispatch`: a tag and `dry_run`; the
  daily schedule comes after the first manual transfer, plan §5 step 5). A manual run for a tag
  whose only items are open transfer pull requests redoes the transfer: it rebuilds
  `rebase/<tag>-jethome`, sets a new check-package status and refreshes the description.
- `tracking.conf`: `known_tags` (the `known-tags` snapshot of the final upstream tags on
  2026-12-06, which are not tracked), `extra_tags` (tracked anyway), `existing_tags` (tags that
  existed on 2026-12-06, with object ids: their signature is not enforced), the bootstrap source.
  The `known-tags` snapshot is never extended.
- `keys/*.asc` and `keys/fingerprints` hold the keys of the upstream release managers; a new key
  comes in a separate pull request with its source and an upstream tag whose `VALIDSIG` it
  produces.
- `make check` runs shellcheck, actionlint and the tests `tests/*.test.sh` on a fixture; CI
  (`ci.yml`) runs the same. `scripts/install-tools.sh` installs the CI tools (versions and SHA256
  pinned).
- The labels `upstream-rebase` and `security` must exist in the repository: without them
  `upstream-check.sh` stops.

## Consumers

- `jethome-iot/buildroot-jhos` — submodule `buildroot`.
- `jethome-iot/tst-firmware-linux` — the JetHub D1+ test environment, pins a commit.
- `jethome-iot/buildroot-recovery-build` — submodule `buildroot`, moving to the fork (plan 0001).
- `jethome-iot/jethub-buildroot-firmware-skeleton` — submodule on `2023.08.x-jethome`.

A new branch or tag for a consumer is announced to its session or to the owner with the commit
and the tag.

## Rules

- **Do not guess.** Versions, release dates and the upstream LTS policy come from `git` and
  upstream `docs/manual/release-engineering.adoc`. Without a source, ask the owner.
- **JetHome series commits** follow the Buildroot style: `package/<name>: <what changed>`,
  English, `Signed-off-by`. Each commit of the series is one change that can be dropped on its
  own once it lands upstream.
- **Supply chain.** Tags listed in `existing_tags` (they existed on 2026-12-06) are taken 7 days
  after their tag date, whatever their signature. Every other tag is new: it is taken no earlier
  than 7 days after both its tag date and its first-seen mark `upstream-seen/<tag>`, and its
  signature is checked against `keys/`; with a rejected signature it goes to a pull request or
  issue with the `security` label, without running upstream code. The 7-day gate is bypassed only
  for a named CVE, with the reason in the commit.
- **Secrets** never reach the repository, plans, CI logs or chat; only the environment and GitHub
  secrets.
- **Self-hosted runners and fork pull requests.** Workflows of a fork pull request come from the
  pull request itself. A fork pull request run is approved only after reading its changes to
  `.github/` and `scripts/`; changes to `.github/` by an external author are not approved.
- **Language.** The repository is public: everything in it is in English — documents, code,
  comments, commit messages, pull requests, issues, review replies and the texts the bot posts.
- **Git on `jethome`.** Conventional commits with the scope `ci`, `scripts`, `docs` or `repo`
  (`feat(scripts): …`). `jethome` changes only through pull requests from `feature/…`, `bugfix/…`
  or `plan/…` branches; force-pushing `jethome` is forbidden.
- **Pull requests.** Work starts with an issue; the pull request refers to it (`Closes #N`).
  Review: extagent review rounds until they converge, then a Copilot review on the latest HEAD. A
  pull request into `jethome` is merged with a merge commit once CI is green, the reviewers have
  no new findings and no thread is open. A transfer pull request `rebase/<tag>-jethome` →
  `<tag>-jethome` is merged with rebase-merge.
- **Records.** `CHANGELOG.md` (Keep a Changelog, `[Unreleased]`) and `DEVHISTORY.md` (hypotheses,
  decisions, what did not work) are updated in the same pull request as the code.
