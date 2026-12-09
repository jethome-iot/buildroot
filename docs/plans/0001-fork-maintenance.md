# 0001. Fork maintenance: checking upstream releases and transferring the JetHome commits

**Date:** 2026-12-06 · **Status:** accepted by the owner on 2026-12-06 (decisions in section 6)

Owner's assignment of 2026-12-06: "jethome-iot/buildroot needs to be put in order: set up a regular
check for new buildroot versions, a check for tags - rebase our fork". The request came from the
tst-firmware-linux session (the JetHub D1+ board environment, plan 0004 there).

## 1. Facts as of 2026-12-06

Checked by `git fetch` from `origin` (github.com/jethome-iot/buildroot) and `upstream`
(gitlab.com/buildroot.org/buildroot).

### 1.1. Repository

- Not a GitHub fork (`isFork: false`), public. The default branch `jethome` is a single commit
  `6b903ff043` (2022-09-29, only `README.md`), with no common history with Buildroot. There are
  no workflows, rulesets or rules for agents.
- Branches: `2022.08.x-jethome`, `2023.05.x-jethome`, `2023.08.x-jethome`, `2023.11.x-jethome`,
  `2024.02.x-jethome`, `2024.08.x-jethome`, `2025.05.x-jethome`, `2026.02.x-jethome`; upstream
  copies `2022.08.x`, `2023.05.x`, `2023.11.x`; `task/57-add-driver-rtl8822cs-to-buildroot`.

### 1.2. The upstream LTS policy differs from the original problem statement

`docs/manual/release-engineering.adoc` in upstream `master`: "Starting with 2025.02, the first
release of every odd-numbered year is a long-term support (LTS) release supported for three years.
LTS releases: 2025.02, 2027.02, 2029.02 ... Non-LTS releases: 2025.05, 2025.08, 2025.11, 2026.02,
... Non-LTS releases are supported until the next release".

Consequences:

- **2026.02 is not LTS.** The series is closed: the last release is `2026.02.3` (2026-06-16), and
  the `upstream/2026.02.x` branch sits on it. Since June there are no security fixes for 2026.02.
- The current LTS is **2025.02.x**: `2025.02.20` (2026-11-17), the branch keeps receiving fixes
  (2026-12-03), supported until 2028.02 is released.
- The next LTS is 2027.02 (expected in February–March 2027).
- The current stable release is `2026.11` (2026-12-03), supported until 2027.02. `2026.08.x` closes
  after 2026.11 is released (commits after `2026.08.2` still land on the branch, a `2026.08.3` is
  possible).

| Tag | Tag date (UTC) | Can be taken from (7-day rule) |
| --- | --- | --- |
| `2025.02.20` | 2026-11-17 | 2026-11-24 |
| `2026.02.3` | 2026-06-16 | 2026-06-23 |
| `2026.08.2` | 2026-11-17 | 2026-11-24 |
| `2026.11` | 2026-12-03 15:03 | 2026-12-10 15:03 |

Upstream tags are annotated and PGP-signed by the release managers (`2026.11` — Peter Korsgaard,
`2025.02.20` and `2026.02.3` — Arnout Vandecappelle).

### 1.3. JetHome commits on top of the series

Counted by comparing patch-ids
(`git log --cherry-pick --right-only <last tag of the series>...<branch>`).

| Branch | Base | JetHome commits |
| --- | --- | --- |
| `2026.02.x-jethome` (`7d2f1f0bf3`, 2026-04-07) | `upstream/2026.02.x` at `2026.02-69-gf3f4ba919e` | `091ef58054 package/amlogic-boot-fip: update to latest` (→ `42d37212`); `7d2f1f0bf3 package/dbus-python: bump to version 1.3.2` |
| `2025.05.x-jethome` (2025-09-08) | `2025.05.1` | amlogic-boot-fip from the `adeepn` fork (2 commits), dbus-python 1.3.2 |
| `2024.08.x-jethome` (2025-10-03) | `2024.08.4` | amlogic-boot-fip from `adeepn` (2), python-gobject 3.50.0, dbus-python 1.3.2, rtl8822cs |
| `2024.02.x-jethome` (2024-05-03) | `2024.02.1` | amlogic-boot-fip from `adeepn` (2) |
| `2023.11.x-jethome` (2024-02-06) | `2023.11.1` | rtl8822cs bump |
| `2023.08.x-jethome` (2023-12-04) | `2023.08.4` | none: clean upstream `2023.08.4` |
| `2023.05.x-jethome` (2023-07-26) | `2023.05.1` | rtl8822cs (new package, style fix, bump) |
| `2022.08.x-jethome` (2022-11-28) | `2022.08.1` | rtl8822cs (new package) |

What of this is needed on recent releases (versions in upstream):

| Package | JetHome | `2025.02.20` | `2026.02.3` | `2026.08.2` | `2026.11` |
| --- | --- | --- | --- | --- | --- |
| dbus-python | 1.3.2 | 1.2.18 | 1.2.18 | 1.2.18 | **1.5.0** |
| amlogic-boot-fip | `42d37212` | `e96b6a69` | `e96b6a69` | **`42d37212`** | **`42d37212`** |
| rtl8822cs | old bumps | newer than JetHome | newer | newer | newer |

Check without writing refs (`git replay --ref-action=print`) of the two `2026.02.x-jethome`
commits:

- onto `2026.02.3` and `2025.02.20` — both apply without conflicts;
- onto `2026.08.2` — the fip commit becomes empty and is dropped, dbus-python remains;
- onto `2026.11` — a conflict in dbus-python (1.5.0 in upstream). On 2026.11 the JetHome series is
  empty: both changes are already in upstream, and from then on the fork keeps only what upstream
  lacks.

### 1.4. Consumers

Search of the `jethome-iot` organization's code (`gh search code`) and of Helmhouse sessions:

| Consumer | Branch | How pinned |
| --- | --- | --- |
| `buildroot-jhos` (private, `master`, 2026-04-09) | `2026.02.x-jethome` | submodule at `7d2f1f0bf3` |
| `tst-firmware-linux` (plan 0004, PR #15) | `2026.02.x-jethome` | the commit tree as an archive by SHA256, no submodule |
| `jethub-buildroot-firmware-skeleton` (2026-06-22) | `2023.08.x-jethome` | submodule at `5abe7bd726` |

`buildroot-recovery-build` (`main`, 2026-11-20) does not use the fork yet: the submodule
`github.com/buildroot/buildroot` at `7fdeadb3b9` = tag `2026.08.1`; it is being switched to the
fork (section 5). The build is `release-jrecovery.yml` on `[self-hosted, ubuntu-latest]`,
`actions/checkout` with `submodules: recursive`, `BR2_EXTERNAL` from its own `buildroot-external/`.
The `jethub_j100` and `jethub_j310` defconfigs do not enable dbus-python and amlogic-boot-fip,
`BR2_GLOBAL_PATCH_DIR` is not set: the JetHome commits of the 2026.08 series (dbus-python) do not
change the recovery build. HAOS is `home-assistant/buildroot`, not a consumer. The branches
2022.08, 2023.05, 2023.11, 2024.02, 2024.08, 2025.05 and `task/57` have no consumers in the
organization's code; builds outside GitHub are unknown. There is no JHOS session in Helmhouse.

## 2. Branch scheme

- For each upstream tag taken into work, a new branch `<tag>-jethome` is created
  (`2026.02.3-jethome`, `2026.11-jethome`). Consumers pin a commit; the branch is only a pointer
  for people.
- The JetHome series is kept as a patch queue: editing a commit of the series means rewriting the
  branch and `git push --force-with-lease`, with no fix-up commits on top (decision 6.3). No
  ruleset is set up on `*-jethome`.
- What consumers pin is not lost on force-push: after each PR merge and each edit of the series,
  the tip of `<tag>-jethome` gets an annotated tag `<tag>-jethome-<N>` (`2026.02.3-jethome-1`,
  then `-2`…); such tags are not moved and not deleted, and a consumer pins the tag's commit
  (decision 6.8). The owner did not choose a ruleset on these tags (6.8), so `br-rebase.sh` keeps
  them immutable: `pin` takes the next free `N` and fails if a tag with that name already exists
  locally or in `origin`; tags are pushed only with `git push origin refs/tags/<name>` without
  `--force` (git rejects replacing an existing tag), and the scripts and workflows have no tag
  deletion commands.
- `<tag>-jethome` = upstream tag + JetHome commits linearly on top. The branch base is defined by
  its name: the JetHome series = `<tag>..<tag>-jethome`, with no separate state file.
- The old `*.x-jethome` branches stay as they are: nothing is written to them and nothing is
  deleted. The exception for the transfer is `2026.02.x-jethome`: it is the series source for the
  first run, and the base is the `merge-base` with `upstream/2026.02.x`.
- `jethome` (the default branch) carries the tooling: workflows, the script, `CLAUDE.md`,
  `AGENTS.md`, `docs/`. GitHub runs scheduled workflows only from the default branch.

## 3. Transferring the series to a new tag

The `scripts/br-rebase.sh` script (bash, shellcheck) runs both locally and in the workflow:

1. The series source is only the accepted state, the tag `<tag>-jethome-<N>` (the largest `N` for
   its tag). The `<tag>-jethome` branches do not serve as a source: until the transfer PR is
   merged, the branch sits on the upstream tag without the series. Selection: the tag with the
   largest upstream tag in the same line, not newer than the target (a bugfix release); if the
   line has none (a new `YYYY.MM`, the first branch of a line such as `2025.02.20-jethome`) — the
   one with the largest upstream tag among all. While there are no `*-jethome-<N>` tags —
   `2026.02.x-jethome`, with the base being the `merge-base` with `upstream/2026.02.x`.
2. The full logical series is transferred, not only the commits of the source branch. A patch
   dropped in the source as already present in upstream may be needed by a target tag of another
   line: fip `42d37212` is empty on `2026.08.2` but needed by `2025.02.20`. Tag ancestry does not
   solve this: bugfix tags are not ancestors of the following `YYYY.MM` (`2026.08.2` and
   `2026.02.3` are not ancestors of `2026.11`). Therefore the message of the tag
   `<tag>-jethome-<N>` contains the series manifest — one line per patch, in order:
   - `applied <sha>` — a commit of this state;
   - `upstream <sha>` — dropped as empty, `<sha>` is the last applied version of the patch;
   - `superseded <tag> <sha>` — removed by a person: upstream has a newer version since `<tag>`
     (dbus-python 1.5.0 in `2026.11`).

   The transfer to target `T` takes all `applied` and `upstream` lines; `superseded <tag>` — only
   if `<tag>` is not an ancestor of `T` (the `YYYY.MM` chain is linked by ancestry: `2026.08` is
   an ancestor of `2026.11`). Those empty on `T` are dropped again, so "already in upstream" is
   decided anew for each target.

   The tag manifest is always built by `br-rebase.sh pin` from the actual commits
   `<tag>..<tip>`: the `applied` lines are their SHAs, matched to the draft by patch-id, then by
   subject; the `upstream` and `superseded` lines are carried over from the draft. The draft is
   the manifest from the transfer PR description or from the empty-series issue, and on a manual
   edit — the manifest of the previous tag. SHAs from the PR description do not get into the tag:
   GitHub rebase-merge creates new commits. A commit with no match in the draft is a new patch
   (`applied`); a draft line with no commit is a `pin` error, the tag is not set, and the
   reconciliation opens an issue. `pin` is run both by the reconciliation (§4) and by a person
   after a manual edit. If a person's edit changes both the content and the subject of a patch, or
   removes a patch, that person passes a corrected draft: `br-rebase.sh pin --draft <file>`, where
   a line can name the previous SHA for the new commit (`applied <new> <previous>`) or mark the
   patch `superseded <tag> <sha>`.
3. Target tag check (decision 6.5):
   - the tag is taken only from upstream: `git ls-remote upstream refs/tags/<tag>` gives the OID,
     `git fetch` of the same ref into `refs/upstream-tags/<tag>` puts it in a separate namespace,
     and the OID must match; no such ref in upstream — refusal, including for a name from
     `workflow_dispatch`. Local tags and `origin` tags are not used;
   - the tag object is annotated, points to a commit, and its `tag` field equals the requested
     name;
   - 7-day age gate. The tag date is set by its author, so for a tag not in `existing_tags` the
     period is also counted from the first-seen mark: an annotated tag `upstream-seen/<tag>` in
     the fork on the same commit, which the bot sets with its own date (`br-rebase.sh mark-seen`).
     No mark, a mark younger than 7 days or a mark on another commit — the tag is not accepted.
     The `upstream-seen/*` marks are not moved and not deleted;
   - signature — by a key from the list. `git verify-tag` checks the signature against the GPG
     keyring of the environment, not against `keys/`, so the script creates a temporary
     `GNUPGHOME`, imports only `keys/*.asc` into it and checks that the fingerprints of the
     imported keys match `keys/fingerprints` (fingerprints of the upstream release managers, each
     with its source). Then `git verify-tag --raw refs/upstream-tags/<tag>` with this
     `GNUPGHOME`: the signature is good if the output has `GOODSIG` and `VALIDSIG`, the primary
     key fingerprint in `VALIDSIG` (the last field) is in `keys/fingerprints`, and there is none
     of `BADSIG`, `ERRSIG`, `EXPSIG`, `EXPKEYSIG`, `REVKEYSIG`, `NO_PUBKEY`. The exit code of
     `git verify-tag` does not work for this: with `EXPKEYSIG` it is 0.
   - The signature result does not stop the transfer (decision 6.5). An existing tag is a
     `<tag>:<tag object OID>` pair from `existing_tags` (`tracking.conf`, a `git ls-remote`
     snapshot as of 2026-12-06): the signature result is written into the PR or issue
     description, and the tag is accepted as is. The tag date does not work for this: it is set
     by the tag author. A new tag with a bad signature is not accepted automatically: the transfer
     goes into a PR or issue with the `security` label and a warning, and a person decides.
     A structure violation (ref, object, name, date) — an issue with the `upstream-rebase` and
     `security` labels, no branches.
4. The manifest commits are transferred one by one onto `<tag>` (`git cherry-pick` in a temporary
   worktree of the work repository: git 2.43 of Ubuntu 24.04 has no `git replay`). Commits that
   become empty after the transfer are dropped and enter the manifest as `upstream`; a conflict —
   exit with a code and a list of the commit and files. The manifest commits are reachable through
   the immutable tags of previous states and `2026.02.x-jethome`.
5. The result is the `<tag>-jethome` branch pointing to the tag itself and, if commits remain in
   the series after the transfer, the `rebase/<tag>-jethome` branch with them (decision 6.2). An
   empty series — all JetHome commits are already in upstream — gives no `rebase/…` branch: GitHub
   does not create a PR without commits.

## 4. Regular check

The `.github/workflows/upstream-check.yml` workflow on the `jethome` branch:

- Trigger: `workflow_dispatch` (inputs — a tag for a manual run and `dry_run`); `schedule` once a
  day is added by a separate pull request in step 5 of §5, after the first manual transfer. This
  workflow has no `pull_request` and `push` triggers.
- Runner: self-hosted, labels from the repository variable `RUNNER_DEFAULT` (following
  tst-firmware-linux, default `["self-hosted","ubuntu-latest"]`, the incus pool).
- `concurrency: upstream-check` — one run at a time.
- Steps:
  1. A full fetch of upstream tags into `refs/upstream-all/*` (the tag date is needed for
     selection, and it exists only in the tag object); final tags `YYYY.MM` and `YYYY.MM.N`,
     `-rc*` are skipped.
  2. First-seen marks: for each tracked tag not in `existing_tags` without an
     `upstream-seen/<tag>` mark, the bot sets one (`mark-seen`); a tag structure violation — an
     issue with the `upstream-rebase` and `security` labels.
     Candidates are all final tags, `YYYY.MM` and bugfix releases of all live lines
     (decision 6.4): the tag and, for a tag not in `existing_tags`, its `upstream-seen/<tag>` mark
     are older than 7 days, there is no `<tag>-jethome-<N>` tag for it, no PR and no issue with
     the `upstream-rebase` label and this tag in any state, and the tag is tracked. Existing
     `<tag>-jethome` and `rebase/<tag>-jethome` branches do not exclude a candidate: a run cut off
     after the push and before the PR or issue is repeated by the next run.
     A rejected transfer (PR closed without merge, issue closed as not planned) is not taken
     again. A manual run (`workflow_dispatch` with a tag) for a tag whose only items are open
     transfer pull requests redoes the transfer and refreshes the pull request — for example after
     fixing the runner setup of check-package. Line liveness is not checked separately: upstream
     publishes bugfix releases only for supported lines. The tracked tags are the final tags
     absent from the `known-tags` snapshot
     (all final upstream tags as of 2026-12-06) and the tags from `extra_tags`: without the
     snapshot the bot would transfer the entire tag history. The tag date does not work for
     selection — it is set by the tag author, and a backdated tag would fall out of the window. A
     lightweight tag passes selection and gets an issue when the mark is set. The first queue
     (`extra_tags`) is `2026.02.3`, `2025.02.20`, `2026.08.2`, and from 2026-12-10 `2026.11`.
  3. For each candidate — `br-rebase.sh verify-tag` and `br-rebase.sh rebase`.
  4. Result checks — in the same run, before the push: `utils/check-package` of the Buildroot tree
     over the files the series changes. This is upstream code: it runs with an empty environment
     and only for a tag with a good signature or from `existing_tags`; for a new tag with a bad
     signature it does not run, and the commit status is failure. Accepted risk (decision 6.9): a
     process of the same user can read `GH_TOKEN` from `/proc/<pid>/environ` of the parent
     process, so a compromised signed upstream release would get a token with write access to the
     fork. The result is a line in the PR description and a commit status (`statuses: write`) on
     the tip of `rebase/<tag>-jethome`; the status is set after this branch is pushed, since it
     cannot be set on a SHA that is not yet on GitHub. Workflows on `pull_request` do not run in
     the transfer PR: GitHub takes them from the PR merge commit, and that is the Buildroot tree
     (it has only `repo-lockdown.yml` with the condition
     `github.repository == 'buildroot/buildroot'`).
  5. Non-empty series → push `<tag>-jethome` (onto the tag; already on the tag — left as is; on
     another commit — an issue instead of the transfer) and `rebase/<tag>-jethome` (the bot's
     branch, `--force-with-lease`), then the commit status, then a PR from the second into the
     first with the `upstream-rebase` label and a description: tag, date, series source,
     transferred and dropped commits, check results, a link to upstream `CHANGES`. Merge —
     rebase-merge, the branch history stays linear.
  6. Empty series → push `<tag>-jethome` (onto the tag) and the issue `upstream-rebase: <tag>`
     with the `upstream-rebase` label and a list of the dropped commits and their upstream
     counterparts; closing the issue as completed is the acceptance.
  7. Conflict → the issue `upstream-rebase: <tag>` with the `upstream-rebase` label: commit,
     files, `git` output, a command for a local rerun. The `<tag>-jethome` branch is not created.
  8. Tag structure violation → an issue with the `upstream-rebase` and `security` labels, no
     branches. Bad signature of a new tag → the `security` label and a warning on the PR or issue
     of steps 5–7 (§3 p. 3).
  9. Every bot PR and every bot issue carries the `upstream-rebase` label and the tag in the
     title: by these, step 2 and the reconciliation find started transfers. The `upstream-rebase`
     and `security` labels are created in the repository before the first run (p. 2 of section 5).
- Reconciliation of the `<tag>-jethome-<N>` tags — in each run, before the candidate search (there
  is no PR merge handler, see p. 4). For each `<tag>-jethome` branch whose tip is not marked with a
  `<tag>-jethome-<N>` tag, the tag `N+1` is set by `br-rebase.sh pin` only if there are no open
  PRs and issues with the `upstream-rebase` label for `<tag>` and the origin of the tip is
  confirmed:
  - the tip equals `merge_commit_sha` of a merged PR `rebase/<tag>-jethome` → `<tag>-jethome` with
    the `upstream-rebase` label (for rebase-merge GitHub writes there the commit the base was moved
    to);
  - the tip equals the upstream tag and the last issue `upstream-rebase: <tag>` is closed as
    completed — an empty series is accepted.

  A tip equal to the upstream tag with no PR and no issue is an unfinished bot transfer (the run
  was cut off after the push): the reconciliation leaves it alone, and step 2 completes the
  transfer. A tip that differs both from the upstream tag and from the `merge_commit_sha` of a
  merged transfer PR is a direct push without `pin`: it gets no tag, and the reconciliation opens
  an issue `upstream-rebase: <tag>` about the unaccepted state of the branch. There is no ruleset
  on the branches (6.3), so a manual edit is accepted by whoever made it: that person runs
  `br-rebase.sh pin` (§3 p. 2).
  A transfer PR closed without merge gives no tag. After a merge the tag appears no later than the
  next daily run; `workflow_dispatch` reconciles immediately.
- `GITHUB_TOKEN` permissions: `contents: write`, `pull-requests: write`, `issues: write`,
  `statuses: write`; no secrets.
- Push risk: a GitHub App token, including `GITHUB_TOKEN`, without the `workflows` permission
  cannot create or change files in `.github/workflows/`. The Buildroot tree has one such file,
  `repo-lockdown.yml`; upstream last changed it in `38dbdc18a8` (2024-07-09), and this commit is
  already in `origin`. If upstream changes the file, the push of a new branch is rejected: the
  workflow opens an issue, and the push is done manually or with a GitHub App token with the
  `workflows` permission from a secret. The first run checks this.
- Public repository and self-hosted runner. For `pull_request` from a fork, GitHub takes the
  workflow from the PR itself: the author can remove any condition from `ci.yml` or add their own
  workflow on the same runners, so YAML does not serve as protection. The protection is settings
  outside the PR:
  - the fork-PR run approval policy `all_external_contributors` on the repository and the
    organization (checked 2026-12-06, `actions/permissions/fork-pr-contributor-approval`): without
    a maintainer's approval a workflow from a fork does not run;
  - a maintainer approves a fork-PR run only after reading the changes in `.github/` and
    `scripts/`; a PR changing `.github/` from an external author is not approved;
  - the condition `head.repo.full_name == github.repository` in `ci.yml` (shellcheck, actionlint,
    script tests) only cuts off unnecessary runs.

  The `Default` runner group (`allows_public_repositories: true`,
  `restricted_to_workflows: false`) is shared across the organization; restricting it to a list of
  workflows changes all repositories and is out of scope for this plan.

## 5. Order of work

1. An issue in `jethome-iot/buildroot` and the PR `plan/fork-maintenance` → `jethome`: this plan,
   `CLAUDE.md`, `AGENTS.md` following tst-firmware-linux (PR, review in rounds of extagent lenses,
   CI, Copilot), `CHANGELOG.md`, `DEVHISTORY.md`.
2. The PR `feature/upstream-check`: `scripts/br-rebase.sh` with tests on a local fixture repository
   (clean transfer, empty commit, conflict, tag younger than 7 days, bad signature),
   `tracking.conf`, `keys/`, `ci.yml`, `upstream-check.yml`; the `upstream-rebase` and `security`
   labels in the repository.
3. The first run manually (`workflow_dispatch`) on `2026.02.3` (decision 6.1); PR merge → a
   message to the tst-firmware-linux session with the tag `2026.02.3-jethome-1` and its commit;
   the same for JHOS.
4. Switching `buildroot-recovery-build` to the fork:
   1. the branch `2026.08.2-jethome` (decision 6.7; the bot's first queue, series source —
      `2026.02.3-jethome`): from the current `2026.08.1`, recovery differs by an upstream bugfix
      release and the unused dbus-python;
   2. a PR in `buildroot-recovery-build` under the rules of that repository: submodule URL
      `https://github.com/jethome-iot/buildroot.git`, `branch = 2026.08.2-jethome`, submodule
      commit — the commit of the tag `2026.08.2-jethome-1`; the `release-jrecovery` build without
      publishing on both boards (j100, j310) is green before the merge. The PR is driven by the
      session of that repository (proposed to the owner via Helmhouse);
   3. after that, recovery follows the 2026.08.x line of the fork (the next bugfix releases) and,
      together with D1+ and JHOS, moves to LTS 2027.02.
5. Enabling the schedule: a separate pull request adds `schedule` to `upstream-check.yml`.

## 6. Owner decisions

1. **Series for D1+ and JHOS — decided by the owner on 2026-12-06:** `2026.02.3-jethome` now, then
   LTS 2027.02. Rejected: `2025.02.20` (a step back in package versions relative to 2026.02 in
   JHOS), `2026.11` (supported only until 2027.02).
2. **Form of the result check — decided by the owner on 2026-12-06:** PR `rebase/<tag>-jethome` →
   `<tag>-jethome` (the branch on the upstream tag, the PR shows only the JetHome commits).
   Rejected: a ready branch and an issue for review.
3. **Ruleset on `*-jethome` — decided by the owner on 2026-12-06: not set up.** The fork is
   maintained by rebasing, force-push into the `*-jethome` branches is needed often, and the
   classic PR-merge scheme does not work here. Force-push — `--force-with-lease`.
4. **What to track — decided by the owner on 2026-12-06:** everything — new `YYYY.MM` and bugfix
   releases of all live lines, 7 days after the tag.
5. **Tag signature check — decided by the owner on 2026-12-06: yes.** `git verify-tag` with the
   keys of the upstream release managers, fingerprints — in `keys/` with the source. Clarified by
   the owner on 2026-12-06, after the finding that Peter Korsgaard's key for `YYYY.MM` publicly
   expired on 2024-05-20: existing tags are accepted as is; a new tag with a bad signature is not
   accepted automatically but goes into a PR or issue with the `security` label. Rejected: an
   `allow-expired` flag for an individual key.
6. **Old branches — accepted with the plan on 2026-12-06:** 2022.08–2025.05, upstream copies,
   `task/57` are left untouched and not tracked.
7. **Tag for switching recovery — decided by the owner on 2026-12-06:** `2026.08.2-jethome` right
   away. Rejected: first `2026.08.1-jethome`, then `2026.08.2`.
8. **Immutable tags — decided by the owner on 2026-12-06: yes.** `<tag>-jethome-<N>` is set after
   each merge and each edit of the series; the tags are not moved and not deleted.
9. **`utils/check-package` in the bot — decided by the owner on 2026-12-07: keep it, the risk is
   recorded** (§4 step 4). Rejected: removing the linter from the bot; a separate job without a
   write token.
