#!/usr/bin/env bash
# Transfer the JetHome patch series onto upstream Buildroot tags.
#
# Runs inside a Buildroot work repository (current directory) that has the
# remotes named by BR_ORIGIN (the fork) and BR_UPSTREAM (upstream Buildroot).
# See docs/plans/0001-fork-maintenance.md, sections 2 and 3.
#
# Commands:
#   verify-tag <tag>            fetch <tag> from upstream into
#                               refs/upstream-tags/<tag> and check it
#   mark-seen <tag> [--no-push] record the first sighting of <tag> as the
#                               tag upstream-seen/<tag> on origin
#   check-gpg-status [<file>]   check `git verify-tag --raw` output (file or
#                               stdin) against keys/fingerprints
#   fetch-pins                  fetch <tag>-jethome-<N> tags from origin
#   source <tag>                print the source of the series for <tag>
#   manifest <source>           print the manifest of a source
#   rebase <tag>                replay the series onto <tag>
#   pin <tag> [--draft <file>] [--expect <sha>] [--push]
#                               tag the tip of <tag>-jethome as the next
#                               <tag>-jethome-<N>; --expect: the tip must be
#                               <sha>
#
# Environment:
#   BR_ORIGIN      fork remote (default: origin)
#   BR_UPSTREAM    upstream remote (default: upstream)
#   BR_KEYS_DIR    keys directory (default: keys/ next to scripts/)
#   BR_CONF        tracking config (default: tracking.conf next to scripts/)
#   BR_NOW         current time, Unix seconds (default: now)
#   BR_OUT         output directory of `rebase` (default: ./br-out/<tag>)

set -euo pipefail

BR_TOOLS=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/lib.sh
. "$BR_TOOLS/scripts/lib.sh"

BR_ORIGIN=${BR_ORIGIN:-origin}
BR_UPSTREAM=${BR_UPSTREAM:-upstream}
BR_KEYS_DIR=${BR_KEYS_DIR:-$BR_TOOLS/keys}
BR_CONF=${BR_CONF:-$BR_TOOLS/tracking.conf}

# N starts at 1 and has no leading zero: bash arithmetic reads 08 as octal.
PIN_RE='^([0-9]{4}\.[0-9]{2}(\.[0-9]+)?)-jethome-([1-9][0-9]*)$'

br_now() { printf '%s\n' "${BR_NOW:-$(date +%s)}"; }

# br_net <command...>: run a command that talks to a remote; a failure is
# transient (network, server) and exits with status 3, so callers retry it
# later instead of reporting the tag as broken.
BR_EXIT_TRANSIENT=3
br_net() {
	"$@" || {
		br_log "transient failure: $*"
		exit "$BR_EXIT_TRANSIENT"
	}
}

br_min_age_days() { br_conf "$BR_CONF" min_age_days || printf '7\n'; }

# --- upstream tag verification ---------------------------------------------

# Read GnuPG status lines (`git verify-tag --raw`) from stdin and accept them
# only for a good signature by a listed primary key. Prints the reason of a
# rejection.
br_check_gpg_status() {
	local fprfile=$1 status fpr="" line bad
	status=$(cat)
	bad=$(grep -Eo '^\[GNUPG:\] (BADSIG|ERRSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY)' <<<"$status" | head -n1) || true
	if [[ -n $bad ]]; then
		printf '%s\n' "${bad#\[GNUPG:\] }"
		return 1
	fi
	line=$(grep -E '^\[GNUPG:\] VALIDSIG ' <<<"$status" | head -n1) || true
	if [[ -z $line ]] || ! grep -Eq '^\[GNUPG:\] GOODSIG ' <<<"$status"; then
		printf 'no GOODSIG/VALIDSIG\n'
		return 1
	fi
	# VALIDSIG <fpr> <date> <ts> <exp> <ver> <res> <pk-algo> <hash> <class> [<primary-fpr>]
	# The primary key fingerprint (field 12) is optional; without it, use the
	# signing key fingerprint, which a subkey signature then fails to match.
	fpr=$(awk '{print (NF >= 12 ? $12 : $3)}' <<<"$line")
	if ! awk -v f="$fpr" '!/^#/ && $1 == f {found = 1} END {exit !found}' "$fprfile"; then
		printf 'key %s not listed\n' "$fpr"
		return 1
	fi
	return 0
}

# Create a GnuPG home with only keys/*.asc and check that the imported
# primary keys are exactly the listed ones. Prints the directory.
br_keyring() {
	local home listed imported
	home=$(mktemp -d)
	chmod 700 "$home"
	shopt -s nullglob
	local keys=("$BR_KEYS_DIR"/*.asc)
	shopt -u nullglob
	((${#keys[@]})) || br_die "no keys in $BR_KEYS_DIR"
	GNUPGHOME=$home gpg --batch --quiet --import "${keys[@]}" 2>/dev/null
	imported=$(GNUPGHOME=$home gpg --batch --with-colons --list-keys |
		awk -F: '$1 == "pub" {want = 1; next} want && $1 == "fpr" {print $10; want = 0}' | sort)
	listed=$(awk '!/^#/ && NF {print $1}' "$BR_KEYS_DIR/fingerprints" | sort)
	if [[ $imported != "$listed" ]]; then
		rm -rf "$home"
		br_die "keys/*.asc do not match keys/fingerprints"
	fi
	printf '%s\n' "$home"
}

# Fetch <tag> from upstream into refs/upstream-tags/<tag> and check its
# structure: the exact upstream ref and object, an annotated tag of this
# name that points to a commit. Prints the tag object id.
br_fetch_upstream_tag() {
	local tag=$1 oid fetched name ttype
	br_is_final_tag "$tag" || br_die "$tag is not a final release tag"
	local refs
	refs=$(br_net git ls-remote "$BR_UPSTREAM" "refs/tags/$tag")
	oid=$(awk '{print $1}' <<<"$refs")
	[[ -n $oid ]] || br_die "$tag: no refs/tags/$tag in $BR_UPSTREAM"
	br_net git fetch --quiet --no-tags "$BR_UPSTREAM" "+refs/tags/$tag:refs/upstream-tags/$tag"
	fetched=$(git rev-parse "refs/upstream-tags/$tag")
	[[ $fetched == "$oid" ]] || br_die "$tag: fetched $fetched, ls-remote $oid"
	ttype=$(git cat-file -t "$fetched")
	[[ $ttype == tag ]] || br_die "$tag: not an annotated tag ($ttype)"
	git rev-parse --verify --quiet "$fetched^{commit}" >/dev/null || br_die "$tag: does not point to a commit"
	name=$(git cat-file -p "$fetched" | awk '/^tag / {print $2; exit}')
	[[ $name == "$tag" ]] || br_die "$tag: tag object names $name"
	printf '%s\n' "$oid"
}

# True if <tag>:<oid> is listed in existing_tags of tracking.conf.
br_existing() {
	local existing
	existing=" $(br_conf "$BR_CONF" existing_tags || true) "
	[[ $existing == *" $1:$2 "* ]]
}

# Unix time when the fork first saw <tag>: the date of the annotated tag
# upstream-seen/<tag> on origin, which marks the upstream commit. Prints
# nothing if there is no such tag; fails if it marks another commit.
br_seen_epoch() {
	local tag=$1 seen
	seen=$(br_net git ls-remote --tags "$BR_ORIGIN" "refs/tags/upstream-seen/$tag")
	[[ -n $seen ]] || return 0
	br_net git fetch --quiet --no-tags "$BR_ORIGIN" "+refs/tags/upstream-seen/$tag:refs/br/seen/$tag"
	[[ $(git cat-file -t "refs/br/seen/$tag") == tag ]] || br_die "upstream-seen/$tag is not an annotated tag"
	[[ $(git rev-parse "refs/br/seen/$tag^{commit}") == "$(git rev-parse "refs/upstream-tags/$tag^{commit}")" ]] ||
		br_die "upstream-seen/$tag marks another commit than upstream $tag"
	git for-each-ref --format='%(taggerdate:unix)' "refs/br/seen/$tag"
}

# Record the first sighting of <tag>: create and push upstream-seen/<tag>
# dated now. The tagger date of an upstream tag is set by its creator, so
# the age gate counts from this mark (plan 0001, §3 p. 3).
cmd_mark_seen() {
	local tag=$1 push=1 now
	[[ ${2:-} == --no-push ]] && push=0
	br_fetch_upstream_tag "$tag" >/dev/null
	if [[ -n $(br_seen_epoch "$tag") ]]; then
		br_log "$tag: already seen"
		return 0
	fi
	now=$(br_now)
	GIT_COMMITTER_DATE="@$now +0000" git tag -f -a -m "upstream-seen/$tag

First seen by the fork: upstream $tag $(git rev-parse "refs/upstream-tags/$tag")" \
		"upstream-seen/$tag" "refs/upstream-tags/$tag^{commit}" >/dev/null
	if ((push)); then
		br_net git push --quiet "$BR_ORIGIN" "refs/tags/upstream-seen/$tag"
	fi
	br_log "$tag: marked seen"
}

# Verify <tag> from upstream. Structural checks and the age gate are
# fatal. The age counts from the tag date and, for a tag not listed in
# existing_tags, also from upstream-seen/<tag>. Prints:
#   signature good | signature rejected <reason>
#   existing yes|no   (<tag>:<object id> listed in existing_tags of tracking.conf)
cmd_verify_tag() {
	local tag=$1 oid tdate age min home status reason rc=0 seen existing=no
	oid=$(br_fetch_upstream_tag "$tag")
	br_existing "$tag" "$oid" && existing=yes
	tdate=$(git for-each-ref --format='%(taggerdate:unix)' "refs/upstream-tags/$tag")
	min=$(br_min_age_days)
	age=$(($(br_now) - tdate))
	((age >= min * 86400)) || br_die "$tag: tagged $((age / 3600)) h ago, needs $min days"
	if [[ $existing == no ]]; then
		seen=$(br_seen_epoch "$tag")
		[[ -n $seen ]] || br_die "$tag: not marked seen yet (mark-seen)"
		age=$(($(br_now) - seen))
		((age >= min * 86400)) || br_die "$tag: first seen $((age / 3600)) h ago, needs $min days"
	fi
	home=$(br_keyring)
	[[ -n $home && -d $home ]] || br_die "no keyring"
	status=$(GNUPGHOME=$home git verify-tag --raw "refs/upstream-tags/$tag" 2>&1) || rc=$?
	rm -rf "$home"
	if reason=$(br_check_gpg_status "$BR_KEYS_DIR/fingerprints" <<<"$status") && ((rc == 0)); then
		printf 'signature good\n'
	else
		[[ -n $reason ]] || reason="git verify-tag exit $rc"
		printf 'signature rejected %s\n' "$reason"
	fi
	printf 'existing %s\n' "$existing"
}

# --- pin tags and manifests -------------------------------------------------

# Fetch every <tag>-jethome-<N> tag of origin; an existing local tag with the
# same name and another object makes the fetch fail.
cmd_fetch_pins() {
	local refs=() name list
	list=$(git ls-remote --tags "$BR_ORIGIN")
	while read -r _ name; do
		name=${name#refs/tags/}
		[[ $name == *'^{}' ]] && continue
		[[ $name =~ $PIN_RE ]] && refs+=("refs/tags/$name:refs/tags/$name")
	done <<<"$list"
	((${#refs[@]})) || return 0
	git fetch --quiet --no-tags "$BR_ORIGIN" "${refs[@]}"
}

# Print pin tags as "<tag> <N> <name>": local tags whose object is the
# same on origin. A local tag that was never published (a dry run, a failed
# push) is not an accepted state.
br_pins() {
	local name oid list local_tags
	declare -A remote=()
	# A fresh work repository has no pin tags yet: fetch the published ones,
	# or source selection would fall back to an older state.
	cmd_fetch_pins
	list=$(git ls-remote --tags "$BR_ORIGIN" 'refs/tags/*-jethome-*')
	while read -r oid name; do
		name=${name#refs/tags/}
		[[ -n $name && $name != *'^{}' ]] || continue
		remote[$name]=$oid
	done <<<"$list"
	local_tags=$(git tag -l '*-jethome-*')
	while read -r name; do
		[[ $name =~ $PIN_RE ]] || continue
		[[ ${remote[$name]:-} == "$(git rev-parse "refs/tags/$name")" ]] || continue
		# A lightweight pin has no manifest: never a source.
		[[ $(git cat-file -t "refs/tags/$name") == tag ]] || continue
		printf '%s %s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}" "$name"
	done <<<"$local_tags"
}

# Print the source of the series for target <tag>: "pin <name>" or
# "bootstrap". Same line, not newer than the target, first; else the newest
# accepted state of any line.
cmd_source() {
	local target=$1 line best="" bestkey=-1 any="" anykey=-1 t n name k pins
	br_is_final_tag "$target" || br_die "$target is not a final release tag"
	line=$(br_line "$target")
	declare -A maxn=()
	pins=$(br_pins)
	while read -r t n name; do
		[[ -n $t ]] || continue
		if [[ -z ${maxn[$t]:-} ]] || ((n > ${maxn[$t]})); then maxn[$t]=$n; fi
	done <<<"$pins"
	for t in "${!maxn[@]}"; do
		k=$(br_vkey "$t")
		if [[ $(br_line "$t") == "$line" ]] && br_ver_le "$t" "$target" && ((k > bestkey)); then
			best=$t
			bestkey=$k
		fi
		if ((k > anykey)); then
			any=$t
			anykey=$k
		fi
	done
	[[ -n $best ]] || best=$any
	if [[ -n $best ]]; then
		printf 'pin %s-jethome-%s\n' "$best" "${maxn[$best]}"
	else
		printf 'bootstrap\n'
	fi
}

# Print the manifest of a source: a pin tag name or "bootstrap".
cmd_manifest() {
	local src=$1 branch base
	if [[ $src == bootstrap ]]; then
		branch=$(br_conf "$BR_CONF" bootstrap_branch) || br_die "no bootstrap_branch in $BR_CONF"
		base=$(br_conf "$BR_CONF" bootstrap_base) || br_die "no bootstrap_base in $BR_CONF"
		git fetch --quiet --no-tags "$BR_ORIGIN" "+refs/heads/$branch:refs/br/bootstrap"
		git rev-list --reverse --no-merges "$base..refs/br/bootstrap" | sed 's/^/applied /'
		return 0
	fi
	[[ $src =~ $PIN_RE ]] || br_die "$src is not a pin tag"
	[[ $(git cat-file -t "refs/tags/$src") == tag ]] || br_die "$src is not an annotated tag"
	# The message must hold a Series: block (it may be empty); every line
	# after it must be a manifest entry, so a damaged manifest never reads
	# as a shorter series.
	git cat-file -p "refs/tags/$src" | awk -v src="$src" '
		/^-----BEGIN PGP/ {exit}
		f && /^$/ {next}
		f && /^(applied|upstream) [0-9a-f]+$/ && length($2) == 40 {print; next}
		f && /^superseded [0-9][0-9][0-9][0-9]\.[0-9][0-9](\.[0-9]+)? [0-9a-f]+$/ && length($3) == 40 {print; next}
		f {printf "error: %s: bad manifest line: %s\n", src, $0 > "/dev/stderr"; bad = 1; exit}
		/^Series:$/ {f = 1}
		END {
			if (!f && !bad) printf "error: %s: no Series: block\n", src > "/dev/stderr"
			exit (bad || !f)
		}'
}

# --- replay -------------------------------------------------------------------

br_patch_id() {
	local diff pid
	diff=$(git show "$1") || return 1
	pid=$(git patch-id --stable <<<"$diff" | awk '{print $1}') || return 1
	[[ -n $pid ]] || return 1
	printf '%s\n' "$pid"
}

# True if superseded <stag> applies to target <tag>: <stag> is an ancestor
# of <tag> (the YYYY.MM chain is linked by ancestry).
br_superseded_for() {
	local stag=$1 target=$2
	git fetch --quiet --no-tags "$BR_UPSTREAM" "+refs/tags/$stag:refs/upstream-tags/$stag" ||
		br_die "superseded $stag: cannot fetch the tag from $BR_UPSTREAM"
	git merge-base --is-ancestor "refs/upstream-tags/$stag^{commit}" "refs/upstream-tags/$target^{commit}"
}

cmd_rebase() {
	local tag=$1 out src wt kind sha stag tip status=applied
	# The tag names the output directory removed below: validate it first.
	br_is_final_tag "$tag" || br_die "$tag is not a final release tag"
	out=${BR_OUT:-$PWD/br-out/$tag}
	# BR_OUT may name any directory: remove only the files rebase writes.
	mkdir -p "$out"
	rm -f "$out/status" "$out/source" "$out/manifest.source" "$out/manifest.draft" "$out/conflict"
	git rev-parse --verify --quiet "refs/upstream-tags/$tag" >/dev/null ||
		br_die "$tag: run verify-tag first"
	# A local <tag>-jethome other than the bare upstream tag holds work:
	# never overwrite it.
	local have
	have=$(git rev-parse --verify --quiet "refs/heads/$tag-jethome" || true)
	if [[ -n $have && $have != "$(git rev-parse "refs/upstream-tags/$tag^{commit}")" ]]; then
		br_die "local branch $tag-jethome is at $have, not on $tag: move it away first"
	fi
	src=$(cmd_source "$tag")
	src=${src#pin }
	printf '%s\n' "$src" >"$out/source"
	cmd_manifest "$src" >"$out/manifest.source"
	wt=$(mktemp -d)
	git worktree add --quiet --detach "$wt" "refs/upstream-tags/$tag^{commit}"
	: >"$out/manifest.draft"
	while read -r kind sha rest; do
		if [[ $kind == superseded ]]; then
			stag=$sha
			sha=$rest
			if br_superseded_for "$stag" "$tag"; then
				printf 'superseded %s %s\n' "$stag" "$sha" >>"$out/manifest.draft"
				continue
			fi
		fi
		if git -C "$wt" cherry-pick "$sha" >/dev/null 2>&1; then
			printf 'applied %s %s\n' "$(git -C "$wt" rev-parse HEAD)" "$sha" >>"$out/manifest.draft"
		elif [[ -z $(git -C "$wt" ls-files -u) ]] && git -C "$wt" diff --cached --quiet; then
			git -C "$wt" cherry-pick --skip >/dev/null 2>&1
			printf 'upstream %s\n' "$sha" >>"$out/manifest.draft"
		else
			{
				printf 'commit %s %s\n' "$sha" "$(git log -1 --format=%s "$sha")"
				git -C "$wt" diff --name-only --diff-filter=U | sed 's/^/file /'
			} >"$out/conflict"
			git -C "$wt" cherry-pick --abort >/dev/null 2>&1 || true
			status=conflict
			break
		fi
	done <"$out/manifest.source"
	tip=$(git -C "$wt" rev-parse HEAD)
	git worktree remove --force "$wt"
	if [[ $status == applied ]] && [[ $tip == "$(git rev-parse "refs/upstream-tags/$tag^{commit}")" ]]; then
		status=empty
	fi
	# A conflict leaves no branches (plan §4 step 7), and only an applied
	# series leaves a rebase branch: drop what an earlier run left. The local
	# <tag>-jethome is on the bare upstream tag here (checked above), so it
	# holds no work.
	if [[ $status == conflict ]]; then
		git update-ref -d "refs/heads/$tag-jethome" 2>/dev/null || true
	else
		git update-ref "refs/heads/$tag-jethome" "refs/upstream-tags/$tag^{commit}"
	fi
	if [[ $status == applied ]]; then
		git update-ref "refs/heads/rebase/$tag-jethome" "$tip"
	else
		git update-ref -d "refs/heads/rebase/$tag-jethome" 2>/dev/null || true
	fi
	printf '%s\n' "$status" >"$out/status"
	br_log "$tag: $status (source $src)"
}

# --- pin ----------------------------------------------------------------------

# Next free N for <tag>: above every local and origin pin tag of <tag>.
br_next_n() {
	local tag=$1 n max=0 name names
	names=$(git tag -l "$tag-jethome-*")
	names+=$'\n'$(git ls-remote --tags "$BR_ORIGIN" "refs/tags/$tag-jethome-*" |
		awk '{sub("refs/tags/", "", $2); sub(/\^\{\}$/, "", $2); print $2}')
	while read -r name; do
		[[ $name =~ $PIN_RE ]] || continue
		[[ ${BASH_REMATCH[1]} == "$tag" ]] || continue
		n=${BASH_REMATCH[3]}
		((n > max)) && max=$n
	done <<<"$names"
	printf '%s\n' $((max + 1))
}

# Build the manifest of <tag>..<tip> against a draft and print it.
# Reject a draft with any line other than a manifest entry ("applied <sha>
# [<old sha>]", "upstream <sha>", "superseded <tag> <sha>") or a blank one:
# a mistyped entry must not vanish from the published manifest.
br_check_draft() {
	awk '
		/^$/ {next}
		/^applied [0-9a-f]+( [0-9a-f]+)?$/ && length($2) == 40 && (NF == 2 || length($3) == 40) {next}
		/^upstream [0-9a-f]+$/ && length($2) == 40 {next}
		/^superseded [0-9][0-9][0-9][0-9]\.[0-9][0-9](\.[0-9]+)? [0-9a-f]+$/ && length($3) == 40 {next}
		{printf "error: bad draft line %d: %s\n", NR, $0 > "/dev/stderr"; bad = 1}
		END {exit bad}' "$1"
}

# Every commit a draft names must exist here, and every superseded tag
# must exist upstream: a later transfer replays or fetches them. Commits of
# upstream and superseded entries are not on the branch being pinned, so a
# fresh work repository finds them only through a published pin tag or the
# bootstrap branch on origin: they must be reachable from one of these.
br_check_draft_refs() {
	local kind a b bad=0 pins name branch
	local published=()
	pins=$(br_pins)
	while read -r _ _ name; do
		[[ -n $name ]] && published+=("refs/tags/$name^{commit}")
	done <<<"$pins"
	if branch=$(br_conf "$BR_CONF" bootstrap_branch) &&
		git fetch --quiet --no-tags "$BR_ORIGIN" "+refs/heads/$branch:refs/br/bootstrap" 2>/dev/null; then
		published+=(refs/br/bootstrap)
	fi
	while read -r kind a b; do
		case $kind in
		applied)
			git cat-file -e "$a^{commit}" 2>/dev/null || { br_log "unknown commit $a"; bad=1; }
			;;
		upstream)
			br_published "$a" "${published[@]}" || bad=1
			;;
		superseded)
			br_published "$b" "${published[@]}" || bad=1
			[[ -n $(git ls-remote "$BR_UPSTREAM" "refs/tags/$a") ]] || { br_log "no tag $a in $BR_UPSTREAM"; bad=1; }
			;;
		esac
	done <"$1"
	return "$bad"
}

# br_published <sha> <ref>...: <sha> is a commit reachable from a ref.
br_published() {
	local sha=$1 ref
	shift
	if ! git cat-file -e "$sha^{commit}" 2>/dev/null; then
		br_log "unknown commit $sha"
		return 1
	fi
	for ref in "$@"; do
		git merge-base --is-ancestor "$sha" "$ref" 2>/dev/null && return 0
	done
	br_log "commit $sha is not reachable from a published pin tag or the bootstrap branch"
	return 1
}

# Called as `manifest=$(br_build_manifest …) || …`, where bash ignores
# errexit: every git call checks its status, so a failure never yields a
# shorter manifest for an immutable tag.
br_build_manifest() {
	local tag=$1 tip=$2 draft=$3 c d pid subj kind sha old base i merges
	declare -A dpid=() dsubj=() match=() emitted=()
	local dapplied=() commits=()
	while read -r kind sha old; do
		[[ $kind == applied ]] || continue
		dapplied+=("$sha")
		dpid[$sha]=$(br_patch_id "$sha") || br_die "patch-id of $sha failed"
		dsubj[$sha]=$(git log -1 --format=%s "$sha") || br_die "subject of $sha failed"
	done <"$draft"
	base=$(git rev-parse "refs/upstream-tags/$tag^{commit}") || br_die "no upstream tag $tag"
	git merge-base --is-ancestor "$base" "$tip" || br_die "$tip does not contain $tag"
	# A merge commit may carry conflict resolutions that a manifest of
	# non-merge commits would lose: the series must be linear.
	merges=$(git rev-list --merges "$base..$tip") || br_die "rev-list $base..$tip failed"
	[[ -z $merges ]] ||
		br_die "$tag..$tip has merge commits: the series must be linear (rebase-merge)"
	local revs
	revs=$(git rev-list --reverse --no-merges "$base..$tip") || br_die "rev-list $base..$tip failed"
	[[ -z $revs ]] || mapfile -t commits <<<"$revs"
	# Match each branch commit to a draft entry: same SHA, explicit
	# "applied <new> <old>" (new is the commit), patch-id, then subject.
	declare -A taken=()
	for c in "${commits[@]}"; do
		if [[ -n ${dpid[$c]:-} && -z ${taken[$c]:-} ]]; then
			match[$c]=$c
			taken[$c]=1
			continue
		fi
		pid=$(br_patch_id "$c") || br_die "patch-id of $c failed"
		subj=$(git log -1 --format=%s "$c") || br_die "subject of $c failed"
		for d in "${dapplied[@]}"; do
			[[ -z ${taken[$d]:-} && ${dpid[$d]} == "$pid" ]] && match[$c]=$d && taken[$d]=1 && break
		done
		[[ -n ${match[$c]:-} ]] && continue
		for d in "${dapplied[@]}"; do
			[[ -z ${taken[$d]:-} && ${dsubj[$d]} == "$subj" ]] && match[$c]=$d && taken[$d]=1 && break
		done
	done
	for d in "${dapplied[@]}"; do
		[[ -n ${taken[$d]:-} ]] || br_die "draft entry applied $d has no commit in $tag..$tip"
	done
	declare -A commit_of=()
	for c in "${commits[@]}"; do
		[[ -n ${match[$c]:-} ]] && commit_of[${match[$c]}]=$c
	done
	# Keep the draft order: upstream and superseded entries stay in place;
	# reaching an applied entry emits the branch commits up to its match, so
	# applied commits keep branch order and new patches keep their position.
	i=0
	while read -r kind sha old; do
		case $kind in
		applied)
			c=${commit_of[$sha]}
			# Already emitted while reaching an earlier draft entry: emitting
			# nothing keeps the following upstream entries in place.
			[[ -z ${emitted[$c]:-} ]] || continue
			while ((i < ${#commits[@]})); do
				[[ -n ${emitted[${commits[i]}]:-} ]] || printf 'applied %s\n' "${commits[i]}"
				emitted[${commits[i]}]=1
				[[ ${commits[i]} == "$c" ]] && { i=$((i + 1)); break; }
				i=$((i + 1))
			done
			;;
		upstream) printf 'upstream %s\n' "$sha" ;;
		superseded) printf 'superseded %s %s\n' "$sha" "$old" ;;
		esac
	done <"$draft"
	for ((; i < ${#commits[@]}; i++)); do
		[[ -n ${emitted[${commits[i]}]:-} ]] || printf 'applied %s\n' "${commits[i]}"
	done
}

cmd_pin() {
	local tag=$1 draft="" push=0 expect="" tip n name msg prev tmpdraft manifest
	br_is_final_tag "$tag" || br_die "$tag is not a final release tag"
	shift
	while (($#)); do
		case $1 in
		--draft)
			draft=$2
			shift 2
			;;
		--push)
			push=1
			shift
			;;
		--expect)
			expect=$2
			shift 2
			;;
		*) br_die "pin: unknown option $1" ;;
		esac
	done
	git rev-parse --verify --quiet "refs/upstream-tags/$tag" >/dev/null ||
		br_die "$tag: run verify-tag first"
	git fetch --quiet --no-tags "$BR_ORIGIN" "+refs/heads/$tag-jethome:refs/br/pin-tip" ||
		br_die "no branch $tag-jethome in $BR_ORIGIN"
	tip=$(git rev-parse refs/br/pin-tip)
	if [[ -n $expect && $tip != "$expect" ]]; then
		br_die "$tag-jethome is at $tip, expected $expect"
	fi
	tmpdraft=$(mktemp)
	if [[ -n $draft ]]; then
		cp "$draft" "$tmpdraft"
	else
		prev=$(br_pins | awk -v t="$tag" '$1 == t' | sort -k2,2n | tail -n1 | awk '{print $3}')
		[[ -n $prev ]] || br_die "$tag: no previous pin tag, pass --draft"
		cmd_manifest "$prev" >"$tmpdraft"
	fi
	# `read` drops a last line without a newline: terminate it.
	[[ ! -s $tmpdraft || -z $(tail -c 1 "$tmpdraft") ]] || printf '\n' >>"$tmpdraft"
	br_check_draft "$tmpdraft" || {
		rm -f "$tmpdraft"
		br_die "$tag: draft rejected"
	}
	br_check_draft_refs "$tmpdraft" || {
		rm -f "$tmpdraft"
		br_die "$tag: draft names unknown commits or tags"
	}
	n=$(br_next_n "$tag")
	name=$tag-jethome-$n
	if git rev-parse --verify --quiet "refs/tags/$name" >/dev/null; then
		br_die "$name already exists"
	fi
	manifest=$(br_build_manifest "$tag" "$tip" "$tmpdraft") || {
		rm -f "$tmpdraft"
		br_die "$name: manifest does not match $tag..$tip"
	}
	rm -f "$tmpdraft"
	msg=$(printf '%s\n\nUpstream: %s\nSeries:\n%s\n' "$name" "$tag" "$manifest")
	git tag -a -m "$msg" "$name" "$tip"
	br_log "$name -> $tip"
	if ((push)) && ! git push --quiet "$BR_ORIGIN" "refs/tags/$name"; then
		git tag -d "$name" >/dev/null
		br_die "$name: push failed, local tag removed"
	fi
	printf '%s\n' "$name"
}

main() {
	local cmd=${1:-}
	(($#)) && shift
	case $cmd in
	verify-tag) cmd_verify_tag "$@" ;;
	mark-seen) cmd_mark_seen "$@" ;;
	check-gpg-status) br_check_gpg_status "$BR_KEYS_DIR/fingerprints" <"${1:-/dev/stdin}" ;;
	fetch-pins) cmd_fetch_pins ;;
	source) cmd_source "$@" ;;
	manifest) cmd_manifest "$@" ;;
	rebase) cmd_rebase "$@" ;;
	pin) cmd_pin "$@" ;;
	*) br_die "usage: br-rebase.sh verify-tag|mark-seen|check-gpg-status|fetch-pins|source|manifest|rebase|pin ..." ;;
	esac
}

main "$@"
