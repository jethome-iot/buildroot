#!/usr/bin/env bash
# Markdown bodies use literal backticks inside single-quoted printf formats.
# shellcheck disable=SC2016
# Daily upstream check: reconcile <tag>-jethome-<N> tags, find candidate
# upstream tags, transfer the JetHome series and hand the result over as a
# pull request or an issue. Plan: docs/plans/0001-fork-maintenance.md, §4.
#
# Usage: upstream-check.sh [<tag>]   (a tag: only that candidate)
#
# Environment:
#   GH_REPO          owner/repo of the fork (required)
#   GH_TOKEN         token for gh and git push (required unless BR_DRY_RUN)
#   BR_WORK          Buildroot work repository (default: ./br-work)
#   BR_ORIGIN_URL    fork URL (default: https://github.com/$GH_REPO.git)
#   BR_UPSTREAM_URL  upstream URL (default: gitlab.com/buildroot.org/buildroot)
#   BR_DRY_RUN       1: no push and no GitHub writes, print them instead
#   BR_NOW, BR_CONF, BR_KEYS_DIR: see br-rebase.sh

set -euo pipefail

BR_TOOLS=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/lib.sh
. "$BR_TOOLS/scripts/lib.sh"

: "${GH_REPO:?GH_REPO is required}"
BR_WORK=${BR_WORK:-$PWD/br-work}
BR_ORIGIN_URL=${BR_ORIGIN_URL:-https://github.com/$GH_REPO.git}
BR_UPSTREAM_URL=${BR_UPSTREAM_URL:-https://gitlab.com/buildroot.org/buildroot.git}
BR_DRY_RUN=${BR_DRY_RUN:-0}
BR_CONF=${BR_CONF:-$BR_TOOLS/tracking.conf}
export BR_CONF BR_ORIGIN=origin BR_UPSTREAM=upstream
BR="$BR_TOOLS/scripts/br-rebase.sh"
LABEL=upstream-rebase
MARK_BEGIN='<!-- br-manifest'
MARK_END='-->'

# --- GitHub and git writes ----------------------------------------------------------

gh_read() { gh api --paginate "$@"; }

gh_write() {
	if [[ $BR_DRY_RUN == 1 ]]; then
		printf 'dry-run: gh api %s\n' "$*" >&2
		printf '{}\n'
		return 0
	fi
	gh api "$@"
}

git_push() {
	if [[ $BR_DRY_RUN == 1 ]]; then
		printf 'dry-run: git push %s\n' "$*" >&2
		return 0
	fi
	git push --quiet "$@"
}

# All issues and pull requests with the label, one JSON object per line:
# {number, title, state, state_reason, pr, body}.
ITEMS=""
load_items() {
	ITEMS=$(gh_read "repos/$GH_REPO/issues?labels=$LABEL&state=all&per_page=100" |
		jq -c '.[] | {number, title, state, state_reason, pr: (.pull_request != null), body: (.body // "")}')
}

# Items whose title names <tag>: "upstream-rebase: <tag>" or "... <tag>: ...".
items_for() {
	local tag=$1
	[[ -n $ITEMS ]] || return 0
	jq -c --arg t "$tag" 'select(.title == "upstream-rebase: \($t)" or (.title | startswith("upstream-rebase: \($t): ")))' <<<"$ITEMS"
}

# Print the manifest block of a body; fail if the block is missing or not
# closed, so a missing manifest never becomes an empty draft.
manifest_from_body() {
	awk -v b="$MARK_BEGIN" -v e="$MARK_END" '$0 == b {f = 1; next} f && $0 == e {done = 1; exit} f {print}
		END {exit !done}'
}

# --- setup ------------------------------------------------------------------------

setup_work() {
	if [[ ! -d $BR_WORK/.git ]]; then
		git init --quiet "$BR_WORK"
		git -C "$BR_WORK" remote add origin "$BR_ORIGIN_URL"
		git -C "$BR_WORK" remote add upstream "$BR_UPSTREAM_URL"
	fi
	cd "$BR_WORK"
	if [[ -n ${GH_TOKEN:-} ]]; then
		# Only for github.com: upstream must never receive the token. An
		# empty helper resets the list inherited from global and system
		# configuration for this repository.
		git config --unset-all credential.helper || true
		git config credential.helper ''
		# shellcheck disable=SC2016 # expanded by git's credential helper shell
		git config credential.https://github.com.helper '!f() { echo username=x-access-token; echo "password=$GH_TOKEN"; }; f'
	fi
	git config user.name "github-actions[bot]"
	git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
	git fetch --quiet --no-tags upstream '+refs/tags/*:refs/upstream-all/*'
	git fetch --quiet --no-tags --prune origin '+refs/heads/*-jethome:refs/remotes/origin/*-jethome'
	"$BR" fetch-pins
	load_remote_pins
	fetch_seen
}

# First-seen marks upstream-seen/<tag> of origin into refs/br/seen/*.
fetch_seen() {
	git fetch --quiet --no-tags --prune origin '+refs/tags/upstream-seen/*:refs/br/seen/*'
}

# Annotated pin tags published on origin, "<name> <commit>" per line. Only
# these count as accepted: a local tag whose push failed does not, and a
# lightweight tag (no peeled ^{} line) has no manifest.
REMOTE_PINS=""
load_remote_pins() {
	REMOTE_PINS=$(git ls-remote --tags origin 'refs/tags/*-jethome-*' |
		awk '{n = $2; sub("refs/tags/", "", n); if (n ~ /\^\{\}$/) {sub(/\^\{\}$/, "", n); print n, $1}}')
}

remote_pins_of() {
	local tag=$1
	awk -v t="$tag" 'index($1, t "-jethome-") == 1 && substr($1, length(t) + 10) ~ /^[1-9][0-9]*$/' <<<"$REMOTE_PINS"
}

check_labels() {
	local have l
	have=$(gh_read "repos/$GH_REPO/labels?per_page=100" | jq -r '.[].name')
	for l in "$LABEL" security; do
		grep -qx "$l" <<<"$have" || br_die "label $l is missing in $GH_REPO"
	done
}

# --- reconciliation (§4 "Pin tag reconciliation") ------------------------------------------

# open_issue_once <title> <key> <body> <labels>: open the issue unless an
# issue with this title whose body holds <key> (the branch tip) exists in
# any state. Reconciliation reports a given tip once, not every day.
open_issue_once() {
	local title=$1 key=$2 body=$3 labels=$4
	if [[ -n $ITEMS ]] && jq -e --arg t "$title" --arg k "$key" \
		'select((.pr | not) and .title == $t and (.body | contains($k)))' <<<"$ITEMS" >/dev/null; then
		return 0
	fi
	open_issue "$title" "$body" "$labels"
}

# Some callers run where bash ignores errexit (`… || return 0`): a failed
# write stops the run explicitly, so an issue is never lost silently.
open_issue() {
	local title=$1 body=$2 labels=$3 args=() l
	IFS=, read -r -a ls <<<"$labels"
	for l in "${ls[@]}"; do args+=(-f "labels[]=$l"); done
	gh_write "repos/$GH_REPO/issues" -f "title=$title" -f "body=$body" "${args[@]}" >/dev/null ||
		br_die "cannot open issue: $title"
	br_log "issue: $title"
}

# True if a pin tag of <tag> on origin points at <commit>.
pinned() {
	local tag=$1 commit=$2
	remote_pins_of "$tag" | awk -v c="$commit" '$2 == c {f = 1} END {exit !f}'
}

reconcile_one() {
	local tag=$1 tip base items open pr num msha draft closed
	tip=$(git rev-parse "refs/remotes/origin/$tag-jethome")
	pinned "$tag" "$tip" && return 0
	items=$(items_for "$tag")
	open=$(jq -c 'select(.state == "open")' <<<"$items")
	[[ -z $open ]] || return 0
	git fetch --quiet --no-tags upstream "+refs/tags/$tag:refs/upstream-tags/$tag"
	base=$(git rev-parse "refs/upstream-tags/$tag^{commit}")
	draft=$(mktemp)
	if [[ $tip == "$base" ]]; then
		closed=$(jq -sc --arg t "upstream-rebase: $tag" 'map(select((.pr | not) and .title == $t)) | max_by(.number) // empty' <<<"$items")
		if [[ -z $items ]]; then
			return 0 # unfinished bot transfer: candidate discovery redoes it
		fi
		if [[ -n $closed ]] && [[ $(jq -r .state_reason <<<"$closed") == completed ]]; then
			if jq -r .body <<<"$closed" | manifest_from_body >"$draft"; then
				pin_tag "$tag" "$draft" "$tip"
			else
				no_manifest "$tag" "$(jq -r .number <<<"$closed")" "$tip"
			fi
		fi
		return 0
	fi
	local prs
	prs=$(jq -c 'select(.pr)' <<<"$items")
	while read -r pr; do
		[[ -n $pr ]] || continue
		num=$(jq -r .number <<<"$pr")
		# Only a merged transfer PR of this repository, rebase/<tag>-jethome
		# into <tag>-jethome, accepts the tip.
		msha=$(gh_read "repos/$GH_REPO/pulls/$num" | jq -r --arg r "$GH_REPO" --arg h "rebase/$tag-jethome" --arg b "$tag-jethome" \
			'select(.merged and .head.repo.full_name == $r and .head.ref == $h and .base.ref == $b) | .merge_commit_sha // empty')
		if [[ $msha == "$tip" ]]; then
			git fetch --quiet --no-tags origin "+refs/pull/$num/head:refs/br/pr-$num"
			if jq -r .body <<<"$pr" | manifest_from_body >"$draft"; then
				pin_tag "$tag" "$draft" "$tip"
			else
				no_manifest "$tag" "$num" "$tip"
			fi
			return 0
		fi
	done <<<"$prs"
	open_issue_once "upstream-rebase: $tag: unaccepted branch state" "$tip" \
		"The tip of \`$tag-jethome\` (\`$tip\`) has no \`$tag-jethome-<N>\` tag and matches neither the upstream tag nor a merged transfer pull request. If it is a manual edit of the series, accept it with \`scripts/br-rebase.sh pin $tag\` (plan 0001, §3 item 2)." \
		"$LABEL"
}

no_manifest() {
	local tag=$1 num=$2 tip=$3
	open_issue_once "upstream-rebase: $tag: pin tag not set" "$tip" \
		"Branch tip \`$tip\`. The description of #$num has no series manifest block (\`$MARK_BEGIN\` … \`$MARK_END\`), so no \`$tag-jethome-<N>\` tag is set. Restore the block or accept the state with \`scripts/br-rebase.sh pin $tag --draft <file>\`." "$LABEL"
}

pin_tag() {
	local tag=$1 draft=$2 tip=$3
	if [[ $BR_DRY_RUN == 1 ]]; then
		printf 'dry-run: br-rebase.sh pin %s --expect %s --push\n' "$tag" "$tip" >&2
		return 0
	fi
	if ! "$BR" pin "$tag" --draft "$draft" --expect "$tip" --push; then
		open_issue_once "upstream-rebase: $tag: pin tag not set" "$tip" \
			"Branch tip \`$tip\`. \`scripts/br-rebase.sh pin $tag\` could not build a manifest from the commits of \`$tag-jethome\`; see the run log." "$LABEL"
	fi
}

reconcile() {
	local ref tag refs
	refs=$(git for-each-ref --format='%(refname)' 'refs/remotes/origin/*-jethome')
	while read -r ref; do
		[[ -n $ref ]] || continue
		tag=${ref#refs/remotes/origin/}
		tag=${tag%-jethome}
		br_is_final_tag "$tag" || continue
		reconcile_one "$tag"
	done <<<"$refs"
}

# --- candidates (§4 step 2) ------------------------------------------------------

# Tracked final upstream tags: missing from the known_tags snapshot, or
# listed in extra_tags. Prints "<tag> <tag date>".
tracked_tags() {
	local known_file extra tag tdate list
	declare -A known=()
	known_file=$(br_conf "$BR_CONF" known_tags) || br_die "no known_tags in $BR_CONF"
	[[ $known_file == /* ]] || known_file=$(dirname "$BR_CONF")/$known_file
	[[ -r $known_file ]] || br_die "cannot read $known_file"
	while read -r tag; do
		[[ -n $tag && $tag != '#'* ]] && known[$tag]=1
	done <"$known_file"
	extra=" $(br_conf "$BR_CONF" extra_tags || true) "
	list=$(git for-each-ref --format='%(refname) %(creatordate:unix)' 'refs/upstream-all/*')
	while read -r tag tdate; do
		[[ -n $tag ]] || continue
		tag=${tag#refs/upstream-all/}
		br_is_final_tag "$tag" || continue
		[[ -z ${known[$tag]:-} || $extra == *" $tag "* ]] || continue
		printf '%s %s\n' "$tag" "$tdate"
	done <<<"$list"
}

# True if <tag> is listed in existing_tags with the upstream object id.
existing_tag() {
	local tag=$1 existing
	existing=" $(br_conf "$BR_CONF" existing_tags || true) "
	[[ $existing == *" $tag:$(git rev-parse "refs/upstream-all/$tag") "* ]]
}

# Mark every tracked tag the fork has not seen yet. The age gate counts
# from this mark, not from the tag date its creator sets.
mark_new_tags() {
	local tag tdate list err
	list=$(tracked_tags)
	while read -r tag tdate; do
		[[ -n $tag ]] || continue
		existing_tag "$tag" && continue
		git rev-parse --verify --quiet "refs/br/seen/$tag" >/dev/null && continue
		[[ -z $(remote_pins_of "$tag") && -z $(items_for "$tag") ]] || continue
		if [[ $BR_DRY_RUN == 1 ]]; then
			printf 'dry-run: br-rebase.sh mark-seen %s\n' "$tag" >&2
			continue
		fi
		err=$(mktemp)
		local rc=0
		"$BR" mark-seen "$tag" 2>"$err" || rc=$?
		if ((rc == 3)); then
			br_log "$tag: transient failure while marking, retried next run: $(cat "$err")"
		elif ((rc != 0)); then
			open_issue "upstream-rebase: $tag: tag verification failed" \
				"$(printf 'Upstream tag `%s` failed verification (ref, object, name):\n\n```\n%s\n```' "$tag" "$(cat "$err")")" \
				"$LABEL,security"
		fi
		rm -f "$err"
	done <<<"$list"
	fetch_seen
}

# True if the only items of <tag> are open transfer pull requests: a manual
# run for <tag> may redo the transfer and refresh them (new branch, status
# and description).
open_transfer_only() {
	local tag=$1 items
	items=$(items_for "$tag")
	[[ -n $items ]] || return 1
	jq -se --arg t "upstream-rebase: $tag" 'all(.pr and .state == "open" and .title == $t)' <<<"$items" >/dev/null
}

candidates() {
	local only=${1:-} now age_days tag tdate list seen
	age_days=$(br_conf "$BR_CONF" min_age_days || printf '7')
	now=${BR_NOW:-$(date +%s)}
	list=$(tracked_tags)
	while read -r tag tdate; do
		[[ -n $tag ]] || continue
		((now - tdate >= age_days * 86400)) || continue
		if ! existing_tag "$tag"; then
			seen=$(git for-each-ref --format='%(taggerdate:unix)' "refs/br/seen/$tag")
			[[ -n $seen ]] || continue
			((now - seen >= age_days * 86400)) || continue
		fi
		[[ -z $(remote_pins_of "$tag") ]] || continue
		if [[ -n $(items_for "$tag") ]]; then
			[[ $tag == "$only" ]] || continue
			open_transfer_only "$tag" || continue
		fi
		printf '%s\n' "$tag"
	done <<<"$list"
}

# --- transfer (§4 steps 3–9) -----------------------------------------------------

# Run upstream utils/check-package on every file the series changes; it
# picks a checker by file name and skips the rest. Upstream code runs with
# an empty environment: GH_TOKEN and the runner variables are not passed.
# /usr/bin comes first in PATH: check-package starts with
# `#!/usr/bin/env python3`, and its modules come from Debian packages of
# the system interpreter (upstream-check.yml installs them).
# Called as `check=$(check_package …) || crc=$?`, where bash ignores
# errexit: every failure is checked explicitly and returned.
check_package() {
	local tag=$1 wt files=() out rc=0 changed f
	wt=$(mktemp -d) || return 2
	if ! git worktree add --quiet --detach "$wt" "rebase/$tag-jethome"; then
		printf 'check-package not run: no worktree\n'
		return 2
	fi
	if ! changed=$(git -C "$wt" diff --name-only "refs/upstream-tags/$tag^{commit}" HEAD); then
		git worktree remove --force "$wt" || true
		printf 'check-package not run: git diff failed\n'
		return 2
	fi
	while read -r f; do
		[[ -n $f && -e $wt/$f ]] && files+=("$f")
	done <<<"$changed"
	if ((${#files[@]} == 0)); then
		out="no changed files"
	else
		out=$(cd "$wt" && env -i PATH=/usr/bin:/bin:/usr/local/bin HOME="$wt" LANG=C.UTF-8 \
			./utils/check-package "${files[@]}" 2>&1) || rc=$?
	fi
	git worktree remove --force "$wt"
	printf '%s\n' "$out"
	return "$rc"
}

# Create <tag>-jethome on origin at the upstream tag. Opens an issue and
# fails if the branch is elsewhere or the push is rejected.
# Called as `push_tag_branch … || return 0`, where bash ignores errexit:
# an empty base would turn the push into a branch deletion, so check it.
push_tag_branch() {
	local tag=$1 labels=$2 base remote
	if ! base=$(git rev-parse --verify "refs/upstream-tags/$tag^{commit}") || [[ -z $base ]]; then
		push_failed "$tag" "$tag-jethome" "$labels"
		return 1
	fi
	remote=$(git rev-parse --verify --quiet "refs/remotes/origin/$tag-jethome" || true)
	if [[ -n $remote && $remote != "$base" ]]; then
		open_issue "upstream-rebase: $tag: branch already exists" \
			"\`$tag-jethome\` on origin is at \`$remote\`, not on the upstream tag; no transfer was made." "$labels"
		return 1
	fi
	if [[ -z $remote ]] && ! git_push origin "$base:refs/heads/$tag-jethome"; then
		push_failed "$tag" "$tag-jethome" "$labels"
		return 1
	fi
}

# A rejected push (for example upstream changed .github/workflows/, which
# GITHUB_TOKEN may not write) becomes an issue; the run goes on.
push_failed() {
	local tag=$1 branch=$2 labels=$3
	open_issue "upstream-rebase: $tag: push rejected" \
		"The push of \`$branch\` was rejected; see the run log. If upstream changed \`.github/workflows/\`, push manually or with a GitHub App token that has the \`workflows\` permission (plan 0001, §4)." "$labels"
}

transfer() {
	local tag=$1 verify sig existing status out src tdate labels warn check crc=0 head old body
	out=$PWD/br-out/$tag
	mkdir -p "$PWD/br-out"
	local vrc=0
	verify=$("$BR" verify-tag "$tag" 2>"$out.err") || vrc=$?
	if ((vrc == 3)); then
		br_log "$tag: transient failure while verifying, retried next run: $(cat "$out.err")"
		return 0
	fi
	if ((vrc != 0)); then
		open_issue "upstream-rebase: $tag: tag verification failed" \
			"$(printf 'Upstream tag `%s` failed verification (ref, object, name, age):\n\n```\n%s\n```' "$tag" "$(cat "$out.err")")" \
			"$LABEL,security"
		return 0
	fi
	sig=$(sed -n 's/^signature //p' <<<"$verify")
	existing=$(sed -n 's/^existing //p' <<<"$verify")
	labels=$LABEL
	warn=""
	if [[ $sig != good ]]; then
		if [[ $existing == yes ]]; then
			warn="Signature: $sig; the tag existed on 2026-12-06 and is taken as it is."
		else
			labels="$LABEL,security"
			warn="**Signature: $sig. New tag: no automatic acceptance; check the signature manually before merging.**"
		fi
	fi
	BR_OUT=$out "$BR" rebase "$tag"
	status=$(cat "$out/status")
	src=$(cat "$out/source")
	tdate=$(git for-each-ref --format='%(taggerdate:short)' "refs/upstream-tags/$tag")
	body=$(printf 'Transfer of the JetHome series onto upstream tag `%s` (%s), series source `%s`.\n\n- Tag signature: %s\n- CHANGES: https://gitlab.com/buildroot.org/buildroot/-/blob/%s/CHANGES\n%s' \
		"$tag" "$tdate" "$src" "$sig" "$tag" "${warn:+$'\n'$warn$'\n'}")
	case $status in
	conflict)
		open_issue "upstream-rebase: $tag" \
			"$(printf '%s\nThe transfer conflicts; branch `%s-jethome` was not created:\n\n```\n%s\n```\n\nReproduce locally: `scripts/br-rebase.sh verify-tag %s && scripts/br-rebase.sh rebase %s`.' \
				"$body" "$tag" "$(cat "$out/conflict")" "$tag" "$tag")" "$labels"
		;;
	empty)
		push_tag_branch "$tag" "$labels" || return 0
		open_issue "upstream-rebase: $tag" \
			"$(printf '%s\nThe series is empty: every JetHome commit is already upstream. Close this issue as completed to accept the empty series.\n\n%s\n%s\n%s' \
				"$body" "$MARK_BEGIN" "$(cat "$out/manifest.draft")" "$MARK_END")" "$labels"
		;;
	applied)
		if [[ $sig != good && $existing != yes ]]; then
			check="not run: the signature of the new tag was rejected, upstream code is not executed"
			crc=1
		else
			check=$(check_package "$tag") || crc=$?
		fi
		push_tag_branch "$tag" "$labels" || return 0
		head=$(git rev-parse "rebase/$tag-jethome")
		old=$(git ls-remote origin "refs/heads/rebase/$tag-jethome" | awk '{print $1}')
		if ! git_push --force-with-lease="refs/heads/rebase/$tag-jethome:$old" origin "$head:refs/heads/rebase/$tag-jethome"; then
			push_failed "$tag" "rebase/$tag-jethome" "$labels"
			return 0
		fi
		gh_write "repos/$GH_REPO/statuses/$head" -f state="$( ((crc == 0)) && echo success || echo failure)" \
			-f context=check-package -f description="utils/check-package on the files of the series" >/dev/null
		local pr prbody
		prbody=$(printf '%s\n- check-package: %s\n\n```\n%s\n```\n\nMerge with rebase-merge; the next run sets the `%s-jethome-<N>` tag.\n\n%s\n%s\n%s' \
			"$body" "$( ((crc == 0)) && echo ok || echo failed)" "$check" "$tag" "$MARK_BEGIN" "$(cat "$out/manifest.draft")" "$MARK_END")
		# A rerun after an interrupted run reuses the open pull request and
		# replaces its body: the branch was rebuilt, maybe from a newer source.
		pr=$(gh_read "repos/$GH_REPO/pulls?state=open&head=${GH_REPO%%/*}:rebase/$tag-jethome" |
			jq -r --arg b "$tag-jethome" '[.[] | select(.base.ref == $b)][0].number // empty')
		if [[ -n $pr ]]; then
			gh_write "repos/$GH_REPO/pulls/$pr" -X PATCH -f title="upstream-rebase: $tag" -f body="$prbody" >/dev/null
		else
			pr=$(gh_write "repos/$GH_REPO/pulls" -f title="upstream-rebase: $tag" -f head="rebase/$tag-jethome" \
				-f base="$tag-jethome" -f body="$prbody" | jq -r '.number // empty')
		fi
		if [[ -n $pr ]]; then
			local la=() l
			IFS=, read -r -a ls <<<"$labels"
			for l in "${ls[@]}"; do la+=(-f "labels[]=$l"); done
			gh_write "repos/$GH_REPO/issues/$pr/labels" "${la[@]}" >/dev/null
		fi
		br_log "pull request: upstream-rebase: $tag"
		;;
	*) br_die "$tag: unknown status $status" ;;
	esac
}

main() {
	local only=${1:-} tag list
	setup_work
	check_labels
	load_items
	reconcile
	load_items
	mark_new_tags
	load_items
	list=$(candidates "$only")
	while read -r tag; do
		[[ -n $tag ]] || continue
		[[ -z $only || $tag == "$only" ]] || continue
		br_log "candidate: $tag"
		transfer "$tag"
	done <<<"$list"
}

main "$@"
