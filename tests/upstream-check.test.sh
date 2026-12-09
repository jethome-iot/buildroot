#!/usr/bin/env bash
# Tests of scripts/upstream-check.sh on the fixture with a fake gh.

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

t_fixture
trap t_cleanup EXIT

export FAKE_GH="$T_ROOT/fake-gh"
mkdir "$FAKE_GH"
export PATH="$TESTS_DIR/fake-gh:$PATH"
export GH_REPO=jethome-iot/buildroot
export BR_WORK="$T_ROOT/check"
export BR_ORIGIN_URL="$T_ROOT/origin.git"
export BR_UPSTREAM_URL="$T_ROOT/upstream"
unset GH_TOKEN
printf '# none\n' >"$T_ROOT/known-tags"
printf 'known_tags=known-tags\n' >>"$BR_CONF"
CHECK="$TOOLS/scripts/upstream-check.sh"
origin() { git -C "$T_ROOT/origin.git" "$@"; }

# --- first run: transfers ------------------------------------------------------------

t_run "early run marks the tags seen" 0 env BR_NOW=$((T_EPOCH + 2000)) "$CHECK"
t_eq "early run: marks on origin" "$(origin tag -l 'upstream-seen/*' | wc -l | tr -d ' ')" "5"
t_eq "early run: no transfer before the age gate" "$(grep -c '^POST .*/pulls$' "$FAKE_GH/log" || true)" "0"
t_run "first run" 0 env GH_TOKEN=secret-token "$CHECK"
t_eq "token helper only for github.com" "$(git -C "$BR_WORK" config --local --get-regexp '^credential\.' | awk '{print $1, NF}')" \
	$'credential.helper 1\ncredential.https://github.com.helper 9'
log=$(cat "$FAKE_GH/log")
t_match "2026.02.1: pull request" "$log" $'POST repos/jethome-iot/buildroot/pulls\n  title=upstream-rebase: 2026.02.1\n  head=rebase/2026.02.1-jethome\n  base=2026.02.1-jethome'
t_match "2026.02.1: check-package status" "$log" "POST repos/jethome-iot/buildroot/statuses/[0-9a-f]{40}"
t_match "2026.05: conflict issue" "$log" $'POST repos/jethome-iot/buildroot/issues\n  title=upstream-rebase: 2026.05\n'
t_match "2026.02.3: unlisted key gets the security label" "$log" \
	$'title=upstream-rebase: 2026.02.3\n[^P]*POST repos/jethome-iot/buildroot/issues/[0-9]+/labels\n  labels\\[\\]=upstream-rebase\n  labels\\[\\]=security'
t_match "2026.02.4: lightweight tag gets a security issue" "$log" \
	$'title=upstream-rebase: 2026.02.4: tag verification failed\n[^P]*labels\\[\\]=security'
t_eq "2026.02.1-jethome on the upstream tag" "$(origin rev-parse refs/heads/2026.02.1-jethome)" \
	"$(git -C "$T_ROOT/upstream" rev-parse '2026.02.1^{commit}')"
t_eq "rebase branch carries two commits" \
	"$(origin rev-list --count refs/heads/2026.02.1-jethome..refs/heads/rebase/2026.02.1-jethome)" "2"
t_eq "check-package ran for the three good transfers only" "$(wc -l <"$T_ROOT/check-calls" | tr -d ' ')" "3"
t_eq "check-package gets no GH_TOKEN" "$(grep -c '^GH_TOKEN=' "$T_ROOT/check-env" || true)" "0"
t_match "check-package gets every changed file" "$(head -n1 "$T_ROOT/check-calls")" "package/a.mk package/b.mk"
t_match "2026.02.3: check-package not run" "$log" "statuses/[0-9a-f]{40}"$'\n'"  state=failure"
t_eq "2026.05: no branch on conflict" "$(origin rev-parse --verify --quiet refs/heads/2026.05-jethome || echo none)" "none"

# --- second run: candidates with items are skipped ------------------------------------

items() {
	jq -n --argjson pr "$1" --arg body "$2" '[
		{number: 101, title: "upstream-rebase: 2026.02.1", state: "closed", state_reason: null,
		 pull_request: (if $pr then {} else null end), body: $body},
		{number: 102, title: "upstream-rebase: 2026.05", state: "open", pull_request: null, body: ""},
		{number: 103, title: "upstream-rebase: 2026.02", state: "open", pull_request: {}, body: ""},
		{number: 104, title: "upstream-rebase: 2026.02.2", state: "open", pull_request: {}, body: ""},
		{number: 105, title: "upstream-rebase: 2026.02.3", state: "open", pull_request: {}, body: ""},
		{number: 106, title: "upstream-rebase: 2026.02.4: tag verification failed", state: "open", pull_request: null, body: ""}
	]'
}

# Merge the 2026.02.1 pull request with new commits, as rebase-merge does.
draft=$(cat "$BR_WORK/br-out/2026.02.1/manifest.draft")
body=$(printf 'text\n\n<!-- br-manifest\n%s\n-->\n' "$draft")
items true "$body" >"$FAKE_GH/items.json"
sim="$T_ROOT/sim"
git -C "$BR_WORK" worktree add -q --detach "$sim" 'refs/upstream-tags/2026.02.1^{commit}'
GIT_COMMITTER_DATE="@$((T_EPOCH + 9000)) +0000" git -C "$sim" cherry-pick \
	"$(git -C "$BR_WORK" rev-parse rebase/2026.02.1-jethome~1)" "$(git -C "$BR_WORK" rev-parse rebase/2026.02.1-jethome)" >/dev/null
merged=$(git -C "$sim" rev-parse HEAD)
git -C "$BR_WORK" worktree remove --force "$sim"
git -C "$BR_WORK" push -q origin "$merged:refs/heads/2026.02.1-jethome" \
	"$(git -C "$BR_WORK" rev-parse rebase/2026.02.1-jethome):refs/pull/101/head"
pull101() {
	jq -n --arg sha "$merged" --arg head "$1" --arg base "$2" \
		'{merged: true, merge_commit_sha: $sha, head: {ref: $head, repo: {full_name: "jethome-iot/buildroot"}}, base: {ref: $base}}'
}
pull101 rebase/2026.02.1-jethome 2026.02.1-jethome >"$FAKE_GH/pull-101.json"
: >"$FAKE_GH/log"

t_run "dry run" 0 env BR_DRY_RUN=1 "$CHECK"
t_eq "dry run: no pin tag on origin" "$(origin tag -l '2026.02.1-jethome-*' | wc -l | tr -d ' ')" "0"
t_eq "dry run: no local pin tag" "$(git -C "$BR_WORK" tag -l '2026.02.1-jethome-*' | wc -l | tr -d ' ')" "0"
t_eq "dry run: no GitHub writes" "$(wc -l <"$FAKE_GH/log" | tr -d ' ')" "0"

cp "$FAKE_GH/items.json" "$FAKE_GH/items.saved"
jq 'map(if .number == 101 then .body = "no manifest here" else . end)' "$FAKE_GH/items.saved" >"$FAKE_GH/items.json"
pull101 feature/other jethome >"$FAKE_GH/pull-101.json"
t_run "run with a pull request merged into another branch" 0 "$CHECK"
t_match "foreign pull request: unaccepted-state issue" "$(cat "$FAKE_GH/log")" \
	"title=upstream-rebase: 2026.02.1: unaccepted branch state"
t_eq "foreign pull request: no pin tag" "$(origin tag -l '2026.02.1-jethome-*' | wc -l | tr -d ' ')" "0"
pull101 rebase/2026.02.1-jethome 2026.02.1-jethome >"$FAKE_GH/pull-101.json"
: >"$FAKE_GH/log"
t_run "run with a manifest-less merged pull request" 0 "$CHECK"
t_match "manifest missing: issue" "$(cat "$FAKE_GH/log")" "title=upstream-rebase: 2026.02.1: pin tag not set"
t_eq "manifest missing: no pin tag" "$(origin tag -l '2026.02.1-jethome-*' | wc -l | tr -d ' ')" "0"
cp "$FAKE_GH/items.saved" "$FAKE_GH/items.json"
: >"$FAKE_GH/log"

t_run "second run pins the merged pull request" 0 "$CHECK"
t_eq "pin tag pushed" "$(origin rev-parse '2026.02.1-jethome-1^{commit}')" "$merged"
t_eq "no new transfers" "$(grep -c '^POST .*/pulls$' "$FAKE_GH/log" || true)" "0"

# --- third run: a direct push is not accepted -----------------------------------------

git -C "$BR_WORK" push -q --force-with-lease="refs/heads/2026.02.1-jethome:$merged" origin "$merged~1:refs/heads/2026.02.1-jethome"
: >"$FAKE_GH/log"
t_run "third run" 0 "$CHECK"
t_match "direct push: unaccepted-state issue" "$(cat "$FAKE_GH/log")" \
	"title=upstream-rebase: 2026.02.1: unaccepted branch state"
t_eq "direct push: no new pin tag" "$(origin tag -l '2026.02.1-jethome-*' | wc -l | tr -d ' ')" "1"

# The closed issue about this tip is not reopened by the next run.
cp "$FAKE_GH/items.json" "$FAKE_GH/items.saved"
jq --arg body "The tip of 2026.02.1-jethome ($(git -C "$BR_WORK" rev-parse "$merged~1")) has no tag" \
	'. + [{number: 300, title: "upstream-rebase: 2026.02.1: unaccepted branch state", state: "closed",
	        state_reason: "not_planned", pull_request: null, body: $body}]' "$FAKE_GH/items.saved" >"$FAKE_GH/items.json"
: >"$FAKE_GH/log"
t_run "run after the unaccepted-state issue was closed" 0 "$CHECK"
t_eq "direct push: no duplicate issue" "$(grep -c 'unaccepted branch state' "$FAKE_GH/log" || true)" "0"
cp "$FAKE_GH/items.saved" "$FAKE_GH/items.json"

# --- an unlabelled open pull request from an interrupted run is reused ---------------

jq 'map(select(.number != 105))' "$FAKE_GH/items.json" >"$FAKE_GH/items.new" && mv "$FAKE_GH/items.new" "$FAKE_GH/items.json"
printf '[{"number": 204, "base": {"ref": "jethome"}}, {"number": 205, "base": {"ref": "2026.02.3-jethome"}}]\n' >"$FAKE_GH/pulls-open.json"
: >"$FAKE_GH/log"
t_run "rerun after an interrupted labelling" 0 "$CHECK" 2026.02.3
t_eq "no second pull request" "$(grep -c '^POST .*/pulls$' "$FAKE_GH/log" || true)" "0"
t_match "existing pull request body replaced" "$(cat "$FAKE_GH/log")" \
	$'PATCH repos/jethome-iot/buildroot/pulls/205\n  title=upstream-rebase: 2026.02.3\n  body=Transfer of the JetHome series'
t_match "labels applied to the existing pull request" "$(cat "$FAKE_GH/log")" \
	$'POST repos/jethome-iot/buildroot/issues/205/labels\n  labels\\[\\]=upstream-rebase\n  labels\\[\\]=security'
rm "$FAKE_GH/pulls-open.json"

# --- empty series accepted through a completed issue ----------------------------------

git -C "$BR_WORK" push -q origin "$(git -C "$T_ROOT/upstream" rev-parse '2026.02.2^{commit}'):refs/heads/2026.02.2-jethome" 2>/dev/null || true
jq --arg body "$(printf 'x\n<!-- br-manifest\nupstream %s\n-->\n' "$T_J1")" \
	'map(if .number == 104 then .state = "closed" | .state_reason = "completed" | .pull_request = null | .body = $body else . end)
	 + [{number: 90, title: "upstream-rebase: 2026.02.2", state: "closed", state_reason: "not_planned", pull_request: null, body: ""}]' \
	"$FAKE_GH/items.json" >"$FAKE_GH/items.new" && mv "$FAKE_GH/items.new" "$FAKE_GH/items.json"
: >"$FAKE_GH/log"
cp "$FAKE_GH/items.json" "$FAKE_GH/items.saved"
jq 'map(if .number == 104 then .body = "no manifest" else . end)' "$FAKE_GH/items.saved" >"$FAKE_GH/items.json"
t_run "empty series without a manifest block" 0 "$CHECK"
t_match "empty series without a manifest: issue" "$(cat "$FAKE_GH/log")" "title=upstream-rebase: 2026.02.2: pin tag not set"
t_eq "empty series without a manifest: no pin tag" "$(origin tag -l '2026.02.2-jethome-*' | wc -l | tr -d ' ')" "0"
cp "$FAKE_GH/items.saved" "$FAKE_GH/items.json"
: >"$FAKE_GH/log"
t_run "fourth run accepts the empty series" 0 "$CHECK"
t_eq "empty series pinned on the upstream tag" "$(origin rev-parse '2026.02.2-jethome-1^{commit}')" \
	"$(git -C "$T_ROOT/upstream" rev-parse '2026.02.2^{commit}')"

# --- a rejected push becomes an issue -------------------------------------------------

up="$T_ROOT/upstream"
git -C "$up" switch -q 2026.02.x
t_write "$up" README "fix 5"
t_commit "$up" "Fix five" $((T_EPOCH + 1100)) -a
t_tag "$up" 2026.02.5 "$T_KEY1" $((T_EPOCH + 1200))
cat >"$T_ROOT/origin.git/hooks/pre-receive" <<'HOOK'
#!/bin/sh
while read -r old new ref; do
	[ "$ref" = refs/heads/2026.02.5-jethome ] && exit 1
done
exit 0
HOOK
chmod +x "$T_ROOT/origin.git/hooks/pre-receive"
: >"$FAKE_GH/log"
t_run "early run marks 2026.02.5 seen" 0 env BR_NOW=$((T_EPOCH + 1300)) "$CHECK" 2026.02.5
: >"$FAKE_GH/log"
t_run "rejected push does not stop the run" 0 "$CHECK" 2026.02.5
t_match "rejected push: issue" "$(cat "$FAKE_GH/log")" "title=upstream-rebase: 2026.02.5: push rejected"
cp "$FAKE_GH/items.json" "$FAKE_GH/items.saved"
jq '. + [{number: 400, title: "upstream-rebase: 2026.02.1: unaccepted branch state", state: "open", pull_request: null, body: ""}]' \
	"$FAKE_GH/items.saved" >"$FAKE_GH/items.json"
t_run "rejected push with a failing issue write stops the run" '!' env FAKE_GH_FAIL_ISSUES=1 "$CHECK" 2026.02.5
t_match "failing issue write is reported" "$T_OUT" "cannot open issue: upstream-rebase: 2026.02.5: push rejected"
cp "$FAKE_GH/items.saved" "$FAKE_GH/items.json"
t_eq "rejected push: no transfer issue or pull request" "$(grep -c -E '^  title=upstream-rebase: 2026.02.5$|^POST .*/pulls$' "$FAKE_GH/log" || true)" "0"
rm "$T_ROOT/origin.git/hooks/pre-receive"

# --- the tracked set comes from the known_tags snapshot, not tag dates ---------------

git -C "$up" switch -q 2026.02.x
t_write "$up" README "fix 11"
t_commit "$up" "Fix eleven" $((T_EPOCH + 40)) -a
t_tag "$up" 2026.02.11 "$T_KEY1" $((T_EPOCH + 50))
printf '2026.02.11\n' >>"$T_ROOT/known-tags"
t_run "dry run with a known tag" 0 env BR_DRY_RUN=1 "$CHECK"
t_eq "known tag is not tracked" "$(grep -c 'mark-seen 2026.02.11' <<<"$T_OUT" || true)" "0"
printf '# none\n' >"$T_ROOT/known-tags"
t_run "dry run with a new, backdated tag" 0 env BR_DRY_RUN=1 "$CHECK"
t_match "backdated new tag is tracked" "$T_OUT" "dry-run: br-rebase.sh mark-seen 2026.02.11"

# --- a failing file listing gives a failed check, not a green one -------------------

real_git=$(command -v git)
mkdir -p "$T_ROOT/shim"
# shellcheck disable=SC2016 # the shim expands "$@" itself
printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = "--name-only" ] && exit 1; done\nexec "%s" "$@"\n' "$real_git" >"$T_ROOT/shim/git"
chmod +x "$T_ROOT/shim/git"
git -C "$up" switch -q master
t_write "$up" NEXT "next"
git -C "$up" add NEXT
t_commit "$up" "Next" $((T_EPOCH + 60))
t_tag "$up" 2026.08 "$T_KEY1" $((T_EPOCH + 70))
t_run "early run marks 2026.08 seen" 0 env BR_NOW=$((T_EPOCH + 2000)) "$CHECK" 2026.08
: >"$FAKE_GH/log"
t_run "transfer with a failing git diff" 0 env PATH="$T_ROOT/shim:$PATH" "$CHECK" 2026.08
t_match "failing git diff: failure status" "$(cat "$FAKE_GH/log")" "statuses/[0-9a-f]{40}"$'\n'"  state=failure"

# --- a transient upstream failure is retried, not reported --------------------------

git -C "$up" switch -q 2026.02.x
t_write "$up" README "fix 12"
t_commit "$up" "Fix twelve" $((T_EPOCH + 30)) -a
t_tag "$up" 2026.02.12 "$T_KEY1" $((T_EPOCH + 35))
mkdir -p "$T_ROOT/shim2"
# shellcheck disable=SC2016 # the shim expands "$@" itself
printf '#!/bin/sh\ncase "$*" in *ls-remote*refs/tags/2026.02.12*) exit 128 ;; esac\nexec "%s" "$@"\n' "$real_git" >"$T_ROOT/shim2/git"
chmod +x "$T_ROOT/shim2/git"
: >"$FAKE_GH/log"
t_run "run with a transient upstream failure" 0 env PATH="$T_ROOT/shim2:$PATH" "$CHECK"
t_eq "transient failure: no issue" "$(grep -c 'upstream-rebase: 2026.02.12' "$FAKE_GH/log" || true)" "0"
t_eq "transient failure: no mark yet" "$(origin tag -l 'upstream-seen/2026.02.12' | wc -l | tr -d ' ')" "0"
t_run "next run marks the tag" 0 "$CHECK"
t_eq "next run: mark set" "$(origin tag -l 'upstream-seen/2026.02.12' | wc -l | tr -d ' ')" "1"

# --- a manual run redoes a transfer that has only an open pull request ---------------

# 2026.08 was transferred above (failing git diff): its pull request is open now.
cp "$FAKE_GH/items.json" "$FAKE_GH/items.saved"
jq 'map(select(.title | startswith("upstream-rebase: 2026.08") | not))
	+ [{number: 500, title: "upstream-rebase: 2026.08", state: "open", pull_request: {}, body: ""}]' \
	"$FAKE_GH/items.saved" >"$FAKE_GH/items.json"
printf '[{"number": 500, "base": {"ref": "2026.08-jethome"}}]\n' >"$FAKE_GH/pulls-open.json"
: >"$FAKE_GH/log"
t_run "daily run leaves an open transfer alone" 0 "$CHECK"
t_eq "daily run: not a candidate" "$(grep -c 'candidate: 2026.08$' <<<"$T_OUT" || true)" "0"
t_eq "daily run: open transfer not refreshed" "$(grep -c '^PATCH repos/jethome-iot/buildroot/pulls/500$' "$FAKE_GH/log" || true)" "0"
: >"$FAKE_GH/log"
t_run "manual run for the tag of an open transfer" 0 "$CHECK" 2026.08
log=$(cat "$FAKE_GH/log")
t_match "manual run: new check-package status" "$log" \
	"POST repos/jethome-iot/buildroot/statuses/[0-9a-f]{40}"$'\n'"  state=success"$'\n'"  context=check-package"
t_match "manual run: transfer pull request refreshed" "$log" \
	$'PATCH repos/jethome-iot/buildroot/pulls/500\n  title=upstream-rebase: 2026.08\n  body=Transfer of the JetHome series onto upstream tag `2026.08`'
t_eq "manual run: no new pull request" "$(grep -c '^POST .*/pulls$' "$FAKE_GH/log" || true)" "0"
cp "$FAKE_GH/items.saved" "$FAKE_GH/items.json"
rm "$FAKE_GH/pulls-open.json"

t_done
