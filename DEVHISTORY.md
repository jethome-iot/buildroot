# DEVHISTORY

Hypotheses, decisions and what did not work — by date.

## 2026-12-06 — plan 0001, fork maintenance

- The original problem statement considered 2026.02 an LTS. Upstream
  `docs/manual/release-engineering.adoc`: LTS — only 2025.02, 2027.02, 2029.02; 2026.02 is closed
  at `2026.02.3`. The owner chose `2026.02.3-jethome` now and the move to LTS 2027.02.
- The JetHome series on `2026.02.x-jethome` is two commits (amlogic-boot-fip `42d37212`,
  dbus-python 1.3.2). Trial transfer with `git replay --ref-action=print`: onto `2026.02.3` and
  `2025.02.20` — clean, onto `2026.08.2` fip drops out as empty, onto `2026.11` a dbus-python
  conflict (1.5.0 in upstream).
- At first the proposal was not to rewrite published branches and to close `*-jethome` with a
  ruleset. The owner rejected it: the fork is maintained by rebasing, force-push is needed often.
  The commits pinned by consumers are preserved by the immutable tags `<tag>-jethome-<N>`.
- The bot transfers everything: new `YYYY.MM` and bugfix releases of all live lines, 7 days after
  the tag, with a check of the tag signature.
- `buildroot-recovery-build` (upstream submodule at `2026.08.1`) is switched directly to
  `2026.08.2-jethome`.
- Codex review of the plan: the series source is only the accepted tags `<tag>-jethome-<N>`
  (before the PR merge the branch sits on the upstream tag without the series); an empty series
  goes through an issue (GitHub does not create a PR without commits); tags are set by the
  reconciliation in each run (there is no merge handler); result checks — as a commit status from
  the same run. `pull_request` in the transfer PR does not work: the workflows are taken from the
  Buildroot tree.
- Codex review, round 3: a transfer to another line by the largest tag lost patches dropped in the
  source as "already in upstream" (fip for `2025.02.20` from `2026.08.2-jethome`). Tag ancestry
  does not help: bugfix tags are not ancestors of the following `YYYY.MM`. Solution — a manifest
  of the full logical series in the message of the tag `<tag>-jethome-<N>`; "already in upstream"
  is decided anew for each target.
- Codex review, round 4: GitHub rebase-merge changes the SHAs, so the tag manifest is built from
  the actually merged commits, and the PR description serves only as a draft.
- Codex review, round 5: the condition in `ci.yml` does not protect self-hosted runners from fork
  PRs — the YAML is taken from the PR. The protection is the approval policy
  `all_external_contributors` (already enabled) and the rule to approve a run only after reading
  `.github/` and `scripts/`.
- Codex review, round 6: a manual edit that changes both the content and the subject of a patch
  broke the matching in `pin`; an explicit draft `pin --draft` was added.
- Copilot review, second pass: `git verify-tag` uses the GPG keyring of the environment — the
  check runs in a temporary `GNUPGHOME` with the keys from `keys/` and a check of the `VALIDSIG`
  fingerprint against the list; the immutability of the `<tag>-jethome-<N>` tags is kept by `pin`
  (a free `N`, push without `--force`, no deletions), the owner did not choose a ruleset on tags.
- Codex review, round 9: `VALIDSIG` also appears with an expired or revoked key — the tag is
  accepted only with exit code 0, `GOODSIG` and without
  `BADSIG`/`ERRSIG`/`EXPSIG`/`EXPKEYSIG`/`REVKEYSIG`.
- Copilot review, third pass: the tag is taken only from upstream by the exact ref and OID
  (otherwise the name from `workflow_dispatch` can be spoofed); the reconciliation sets a tag only
  on a tip equal to the `merge_commit_sha` of a merged transfer PR or to an accepted empty series
  — a direct push without `pin` gives an issue, not an accepted state.
- Codex review, round 11: the reconciliation does not open an issue for a branch sitting on a bare
  upstream tag — that is an unfinished bot transfer, and step 2 completes it.

## 2026-12-06 — transfer tooling

- Peter Korsgaard's key for `YYYY.MM` (`F0A589A5…ED04E0FBE016E856`) on keyserver.ubuntu.com and
  pgp.surfnet.nl expired on 2024-05-20, and keys.openpgp.org and WKD have no fresh copy; the tags
  `2025.02`…`2026.11` are signed with it, gpg gives `EXPKEYSIG`. The 2026.11 tarball is signed
  with his DSA key `AB07D806…B025BA8B59C36319`, which has no expiry. No reports of this were found
  online. An `allow-expired` flag was proposed — the owner rejected it: existing tags are accepted
  as is, a new tag with a bad signature goes into a PR or issue with the `security` label.
- `git verify-tag` returns 0 even with `EXPKEYSIG`: the signature is decided by parsing the GnuPG
  statuses.
- `2025.05.4` and `2025.08.4` in upstream are lightweight tags; the bot rejects such tags (issue).
- Transfer — `git cherry-pick` in a temporary worktree: git 2.43 of Ubuntu 24.04 has no
  `git replay`, and the tests also run in a `ubuntu:24.04` container.
- The candidate date comes from the tag object, so the bot does a full fetch of upstream tags.
- Copilot review of PR #3: an "existing tag" was determined by the tag date, which is set by the
  tag author — replaced with the `existing_tags` list with tag object OIDs; a lightweight tag
  `<tag>-jethome-<N>` does not serve as a source (it has no manifest).
- Copilot review of PR #3: `env -i` does not isolate `utils/check-package` — a process of the same
  user reads the parent's `GH_TOKEN` via `/proc`. Options: remove the linter, a separate job
  without a token, accept the risk. The owner on 2026-12-07: keep it and record the risk (plan,
  decision 6.9).
- Copilot review of PR #3: the tag date is set by its author, and a backdated signed tag passed
  the 7-day age gate immediately. The gate is also counted from the `upstream-seen/<tag>` mark,
  which the bot sets in the fork with its own date on first seeing the tag; tags from
  `existing_tags` — by the tag date.
- Copilot review of PR #3: selection by `min_tag_date` relied on the tag date — a backdated tag
  silently fell out of the window; replaced with the `known-tags` snapshot (all final upstream
  tags as of 2026-12-06) and `extra_tags`. The number `<N>` of the tag `<tag>-jethome-<N>` has no
  leading zero: bash reads `08` as an octal number.
- The repository is public, yet the language rule was copied from a private repository: documents,
  pull request descriptions, review replies and the bot's texts were in Russian. Owner decision of
  2026-12-07: everything in the repository is in English; the Russian review replies were
  deleted, the documents, descriptions and bot texts translated.

## 2026-12-09 — first transfer

- First live run of `upstream-check` on `2026.02.3` (dry run, then real): clean transfer of both
  JetHome commits from the bootstrap branch, good tag signature, branch pushes accepted with
  `GITHUB_TOKEN`; transfer pull request #4. `utils/check-package` failed: the runner lacks the
  Python modules `flake8` and `magic`, which upstream's CI image installs as `python3-flake8` and
  `python3-magic`; the workflow now installs them.
