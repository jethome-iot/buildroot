#!/usr/bin/env bash
# Tests of scripts/br-rebase.sh on a local fixture (tests/lib.sh).

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

t_fixture
trap t_cleanup EXIT
cd "$T_WORK"

# --- check-gpg-status -----------------------------------------------------------

fpr=$T_KEY1
good=$(printf '[GNUPG:] GOODSIG X Y\n[GNUPG:] VALIDSIG S 2026-01-01 1 0 4 0 22 8 00 %s\n' "$fpr")
t_run "gpg status: good signature by a listed key" 0 "$BR" check-gpg-status <<<"$good"
t_run "gpg status: EXPKEYSIG is rejected" 1 "$BR" check-gpg-status \
	<<<"$(printf '[GNUPG:] EXPKEYSIG X Y\n[GNUPG:] VALIDSIG S 2026-01-01 1 0 4 0 22 8 00 %s\n' "$fpr")"
t_eq "gpg status: rejection names EXPKEYSIG" "$T_OUT" "EXPKEYSIG"
t_run "gpg status: REVKEYSIG with GOODSIG is rejected" 1 "$BR" check-gpg-status \
	<<<"$(printf '%s\n[GNUPG:] REVKEYSIG X Y\n' "$good")"
t_run "gpg status: unlisted key is rejected" 1 "$BR" check-gpg-status \
	<<<"$(printf '[GNUPG:] GOODSIG X Y\n[GNUPG:] VALIDSIG S 2026-01-01 1 0 4 0 22 8 00 %s\n' "$T_KEY2")"
t_run "gpg status: VALIDSIG without the optional primary fingerprint" 0 "$BR" check-gpg-status \
	<<<"$(printf '[GNUPG:] GOODSIG X Y\n[GNUPG:] VALIDSIG %s 2026-01-01 1 0 4 0 22 8 00\n' "$fpr")"
t_run "gpg status: subkey signature without the primary fingerprint is rejected" 1 "$BR" check-gpg-status \
	<<<"$(printf '[GNUPG:] GOODSIG X Y\n[GNUPG:] VALIDSIG %040d 2026-01-01 1 0 4 0 22 8 00\n' 5)"
t_run "gpg status: VALIDSIG without GOODSIG is rejected" 1 "$BR" check-gpg-status \
	<<<"$(printf '[GNUPG:] VALIDSIG S 2026-01-01 1 0 4 0 22 8 00 %s\n' "$fpr")"

# --- mark-seen --------------------------------------------------------------------

# The fork saw the fixture tags early: the age gate counts from these marks.
for t in 2026.02 2026.02.1 2026.02.2 2026.02.3 2026.05; do
	BR_NOW=$((T_EPOCH + 2000)) "$BR" mark-seen "$t" 2>/dev/null
done
t_eq "mark-seen: marks pushed to origin" "$(git ls-remote --tags origin 'refs/tags/upstream-seen/*' | grep -vc '\^{}')" "5"
t_run "mark-seen: a second mark is a no-op" 0 "$BR" mark-seen 2026.02.1
t_match "mark-seen: already seen" "$T_OUT" "already seen"
t_run "mark-seen: a lightweight tag is fatal" 1 "$BR" mark-seen 2026.02.4

# --- verify-tag -------------------------------------------------------------------

t_run "verify-tag: signed upstream tag" 0 "$BR" verify-tag 2026.02.1
t_eq "verify-tag: good signature, not existing" "$T_OUT" $'signature good\nexisting no'
t_run "verify-tag: tag signed by an unlisted key passes structure" 0 "$BR" verify-tag 2026.02.3
t_match "verify-tag: unlisted key reported" "$T_OUT" '^signature rejected (ERRSIG|NO_PUBKEY)'
t_run "verify-tag: lightweight tag is fatal" 1 "$BR" verify-tag 2026.02.4
t_run "verify-tag: missing upstream tag is fatal" 1 "$BR" verify-tag 2026.02.9
t_run "verify-tag: rc tag name is fatal" 1 "$BR" verify-tag 2026.05-rc1
up="$T_ROOT/upstream"
git -C "$up" switch -q 2026.02.x
t_write "$up" README "fix 6"
t_commit "$up" "Fix six" $((T_EPOCH + 1400)) -a
t_tag "$up" 2026.02.6 "$T_KEY1" $((T_EPOCH + 1500))
t_run "verify-tag: an unmarked new tag is fatal" 1 "$BR" verify-tag 2026.02.6
t_match "verify-tag: not marked" "$T_OUT" "not marked seen"
"$BR" mark-seen 2026.02.6 2>/dev/null
t_run "verify-tag: an old-dated tag seen just now is fatal" 1 "$BR" verify-tag 2026.02.6
t_match "verify-tag: first seen" "$T_OUT" "first seen 0 h ago"
t_run "verify-tag: seen 8 days ago" 0 env BR_NOW=$((BR_NOW + 8 * 86400)) "$BR" verify-tag 2026.02.6
t_write "$up" README "fix 8"
t_commit "$up" "Fix eight" $((T_EPOCH + 1600)) -a
t_tag "$up" 2026.02.8 "$T_KEY1" $((T_EPOCH + 1700))
git tag -a -m forged upstream-seen/2026.02.8 "$T_BASE"
git push -q origin refs/tags/upstream-seen/2026.02.8
t_run "verify-tag: a mark on another commit is fatal" 1 "$BR" verify-tag 2026.02.8
t_match "verify-tag: mark mismatch" "$T_OUT" "marks another commit"
git -C "$up" switch -q master

t_run "verify-tag: tag younger than 7 days is fatal" 1 \
	env BR_NOW=$((T_EPOCH + 300 + 6 * 86400)) "$BR" verify-tag 2026.02.1
BR_CONF_SAVED=$BR_CONF
BR_CONF="$T_ROOT/tracking-trusted.conf"
sed "s/^existing_tags=.*/existing_tags=2026.02.1:0000 2026.02.3:$(git -C "$T_ROOT/upstream" rev-parse refs/tags/2026.02.3)/" \
	"$BR_CONF_SAVED" >"$BR_CONF"
t_run "verify-tag: tag listed in existing_tags" 0 env BR_CONF="$BR_CONF" "$BR" verify-tag 2026.02.3
t_match "verify-tag: existing yes" "$T_OUT" $'\nexisting yes$'
t_run "verify-tag: listed name with another object is not existing" 0 env BR_CONF="$BR_CONF" "$BR" verify-tag 2026.02.1
t_match "verify-tag: existing no" "$T_OUT" $'\nexisting no$'
BR_CONF=$BR_CONF_SAVED
git tag -m forged 2026.02.2 "$T_BASE"
t_run "verify-tag: a local tag of the same name is ignored" 0 "$BR" verify-tag 2026.02.2
t_eq "verify-tag: upstream object verified" "$T_OUT" $'signature good\nexisting no'
t_eq "verify-tag: upstream object in refs/upstream-tags" \
	"$(git rev-parse refs/upstream-tags/2026.02.2)" "$(git -C "$T_ROOT/upstream" rev-parse refs/tags/2026.02.2)"
git tag -d 2026.02.2 >/dev/null

# --- source and rebase ------------------------------------------------------------

t_eq "source: bootstrap before any pin tag" "$("$BR" source 2026.02.1)" "bootstrap"

"$BR" verify-tag 2026.02.2 >/dev/null
"$BR" verify-tag 2026.05 >/dev/null

t_run "rebase 2026.02.1" 0 "$BR" rebase 2026.02.1
t_eq "rebase 2026.02.1: status" "$(cat br-out/2026.02.1/status)" "applied"
t_eq "rebase 2026.02.1: two commits on the tag" \
	"$(git rev-list --count refs/upstream-tags/2026.02.1..rebase/2026.02.1-jethome)" "2"
t_eq "rebase 2026.02.1: branch on the upstream tag" \
	"$(git rev-parse 2026.02.1-jethome)" "$(git rev-parse 'refs/upstream-tags/2026.02.1^{commit}')"

t_run "rebase 2026.02.2" 0 "$BR" rebase 2026.02.2
t_eq "rebase 2026.02.2: J1 dropped as upstream" \
	"$(awk '{print $1, $NF}' br-out/2026.02.2/manifest.draft)" "upstream $T_J1"$'\n'"applied $T_J2"

t_run "rebase 2026.05" 0 "$BR" rebase 2026.05
t_eq "rebase 2026.05: conflict" "$(cat br-out/2026.05/status)" "conflict"
t_match "rebase 2026.05: conflicting commit and file" "$(cat br-out/2026.05/conflict)" \
	"^commit $T_J2 package/b: bump to version 2"$'\n'"file package/b.mk$"
t_eq "rebase 2026.05: no target branch" \
	"$(git rev-parse --verify --quiet refs/heads/2026.05-jethome || echo none)" "none"
git update-ref refs/heads/rebase/2026.05-jethome "$T_BASE"
git update-ref refs/heads/2026.05-jethome 'refs/upstream-tags/2026.05^{commit}'
t_run "rebase 2026.05 again with stale branches" 0 "$BR" rebase 2026.05
t_eq "rebase 2026.05: stale target branch removed" \
	"$(git rev-parse --verify --quiet refs/heads/2026.05-jethome || echo none)" "none"
t_eq "rebase 2026.05: no rebase branch" \
	"$(git rev-parse --verify --quiet rebase/2026.05-jethome || echo none)" "none"

# --- pin --------------------------------------------------------------------------

# Simulate a rebase-merge: the series lands on 2026.02.1-jethome as new commits.
sim="$T_ROOT/sim"
git worktree add -q --detach "$sim" 'refs/upstream-tags/2026.02.1^{commit}'
GIT_COMMITTER_DATE="@$((T_EPOCH + 5000)) +0000" git -C "$sim" cherry-pick \
	"$(git rev-parse rebase/2026.02.1-jethome~1)" "$(git rev-parse rebase/2026.02.1-jethome)" >/dev/null
merged=$(git -C "$sim" rev-parse HEAD)
git worktree remove --force "$sim"
git push -q origin "$merged:refs/heads/2026.02.1-jethome"

t_run "pin: first tag from the rebase draft" 0 "$BR" pin 2026.02.1 --draft br-out/2026.02.1/manifest.draft --push
t_eq "pin: name" "$(tail -n1 <<<"$T_OUT")" "2026.02.1-jethome-1"
t_eq "pin: tag on the merged tip" "$(git rev-parse '2026.02.1-jethome-1^{commit}')" "$merged"
t_eq "pin: manifest holds merged SHAs" "$("$BR" manifest 2026.02.1-jethome-1)" \
	"applied $(git rev-parse "$merged~1")"$'\n'"applied $merged"
t_eq "pin: pushed to origin" "$(git ls-remote origin refs/tags/2026.02.1-jethome-1 | wc -l | tr -d ' ')" "1"

t_run "pin: --expect another tip is fatal" 1 "$BR" pin 2026.02.1 --expect "$(git rev-parse "$merged~1")"
printf '#!/bin/sh\nexit 1\n' >"$T_ROOT/origin.git/hooks/pre-receive"
chmod +x "$T_ROOT/origin.git/hooks/pre-receive"
t_run "pin: rejected push is fatal" 1 "$BR" pin 2026.02.1 --push
t_eq "pin: no local tag after a rejected push" \
	"$(git rev-parse --verify --quiet refs/tags/2026.02.1-jethome-2 || echo none)" "none"
rm "$T_ROOT/origin.git/hooks/pre-receive"
t_run "pin: second tag takes the next N" 0 "$BR" pin 2026.02.1 --expect "$merged"
t_eq "pin: next N" "$(tail -n1 <<<"$T_OUT")" "2026.02.1-jethome-2"

printf 'applied %s\n' "$T_J1" >"$T_ROOT/bad.draft"
printf 'applied %s\n' "$(git rev-parse rebase/2026.02.2-jethome)" >>"$T_ROOT/bad.draft"
printf 'applied %s\n' "$(git hash-object -t commit -w --stdin <<<"tree $(git rev-parse "$merged^{tree}")
author A <a@x> 1 +0000
committer A <a@x> 1 +0000

unrelated")" >>"$T_ROOT/bad.draft"
t_run "pin: draft entry without a commit is fatal" 1 "$BR" pin 2026.02.1 --draft "$T_ROOT/bad.draft"
t_eq "pin: no tag after a failed pin" \
	"$(git rev-parse --verify --quiet refs/tags/2026.02.1-jethome-3 || echo none)" "none"

git tag -f -m other 2026.02.1-jethome-9 'refs/upstream-tags/2026.02.1^{commit}' >/dev/null
git push -q origin refs/tags/2026.02.1-jethome-9
git tag -d 2026.02.1-jethome-9 >/dev/null
git tag -m local 2026.02.1-jethome-9 "$merged"
t_run "fetch-pins: a local tag with another object fails" 1 "$BR" fetch-pins
git tag -d 2026.02.1-jethome-9 >/dev/null
t_run "fetch-pins: fetches origin pin tags" 0 "$BR" fetch-pins

# --- source after pins, superseded --------------------------------------------------

t_eq "source: same line" "$("$BR" source 2026.02.2)" "pin 2026.02.1-jethome-9"
t_eq "source: other line takes the newest state" "$("$BR" source 2026.05)" "pin 2026.02.1-jethome-9"

# J2 is superseded from 2026.05 on: the branch keeps only J1.
git push -q --force-with-lease="refs/heads/2026.02.1-jethome:$merged" origin "$merged~1:refs/heads/2026.02.1-jethome"
draft="$T_ROOT/superseded.draft"
printf 'applied %s\nsuperseded 2026.05 %s\n' "$(git rev-parse "$merged~1")" "$merged" >"$draft"
t_run "pin: superseded entry is carried over" 0 "$BR" pin 2026.02.1 --draft "$draft" --push
sup=$(tail -n1 <<<"$T_OUT")
t_eq "pin: superseded manifest" "$("$BR" manifest "$sup")" \
	"applied $(git rev-parse "$merged~1")"$'\n'"superseded 2026.05 $merged"
t_eq "source: highest N of the tag" "$("$BR" source 2026.05)" "pin $sup"

t_run "rebase 2026.05 with J2 superseded" 0 "$BR" rebase 2026.05
t_eq "rebase 2026.05: applied without conflict" "$(cat br-out/2026.05/status)" "applied"
t_eq "rebase 2026.05: J2 stays superseded" "$(awk '$1 == "superseded" {print $2, $3}' br-out/2026.05/manifest.draft)" \
	"2026.05 $merged"
t_run "rebase 2026.02.2 replays the superseded patch" 0 "$BR" rebase 2026.02.2
t_eq "rebase 2026.02.2: J1 upstream, J2 applied" "$(awk '{print $1}' br-out/2026.02.2/manifest.draft | tr '\n' ' ')" \
	"upstream applied "

# Manifest order follows the draft: upstream J1 stays before applied J2.
git push -q origin "$(git rev-parse rebase/2026.02.2-jethome):refs/heads/2026.02.2-jethome"
real_git=$(command -v git)
mkdir -p "$T_ROOT/shim"
# shellcheck disable=SC2016 # the shim expands "$@" itself
printf '#!/bin/sh\ncase "$*" in *"rev-list --reverse"*) exit 128 ;; esac\nexec "%s" "$@"\n' "$real_git" >"$T_ROOT/shim/git"
chmod +x "$T_ROOT/shim/git"
before=$(git tag -l '2026.02.2-jethome-*' | wc -l | tr -d ' ')
printf 'upstream %s\n' "$T_J1" >"$T_ROOT/upstream-only.draft"
t_run "pin: a failing rev-list is fatal" 1 env PATH="$T_ROOT/shim:$PATH" "$BR" pin 2026.02.2 --draft "$T_ROOT/upstream-only.draft"
t_eq "pin: no tag after a failing rev-list" "$(git tag -l '2026.02.2-jethome-*' | wc -l | tr -d ' ')" "$before"
t_run "pin keeps the draft order" 0 "$BR" pin 2026.02.2 --draft br-out/2026.02.2/manifest.draft
t_eq "pin: upstream entry before the applied one" "$("$BR" manifest "$(tail -n1 <<<"$T_OUT")" | awk '{print $1}' | tr '\n' ' ')" \
	"upstream applied "
t_eq "source ignores an unpublished pin tag" "$("$BR" source 2026.02.3)" "pin $sup"

git update-ref refs/heads/2026.02.1-jethome "$merged"
t_run "rebase: a local branch holding work is not overwritten" 1 "$BR" rebase 2026.02.1
t_eq "rebase: local branch kept" "$(git rev-parse refs/heads/2026.02.1-jethome)" "$merged"
git update-ref refs/heads/2026.02.1-jethome 'refs/upstream-tags/2026.02.1^{commit}'

git tag 2026.02.1-jethome-50 "$merged"
git push -q origin refs/tags/2026.02.1-jethome-50
t_eq "source: a lightweight pin is never a source" "$("$BR" source 2026.02.3)" "pin $sup"
t_run "manifest: a lightweight pin is fatal" 1 "$BR" manifest 2026.02.1-jethome-50

# Draft order B, A, U, C against branch order A, B, C: U stays before C.
ow="$T_ROOT/ow"
git worktree add -q --detach "$ow" "$merged"
t_write "$ow" package/c.mk "C_VERSION = 2"
git -C "$ow" add package/c.mk
GIT_COMMITTER_DATE="@$((T_EPOCH + 9400)) +0000" git -C "$ow" commit -q -m "package/c: add"
ctip=$(git -C "$ow" rev-parse HEAD)
git worktree remove --force "$ow"
git push -q --force-with-lease="refs/heads/2026.02.1-jethome:$(git ls-remote origin refs/heads/2026.02.1-jethome | awk '{print $1}')" \
	origin "$ctip:refs/heads/2026.02.1-jethome"
printf 'applied %s\napplied %s\nupstream %s\napplied %s\n' "$merged" "$merged~1" "$T_J1" "$ctip" |
	sed "s/$merged~1/$(git rev-parse "$merged~1")/" >"$T_ROOT/order.draft"
t_run "pin with a reordered draft" 0 "$BR" pin 2026.02.1 --draft "$T_ROOT/order.draft"
t_eq "pin: upstream entry stays before the dependent patch" \
	"$("$BR" manifest "$(tail -n1 <<<"$T_OUT")" | awk '{print $1}' | tr '\n' ' ')" "applied applied upstream applied "

# A merge commit in the series is refused.
mw="$T_ROOT/mw"
git worktree add -q --detach "$mw" "$merged~1"
GIT_COMMITTER_DATE="@$((T_EPOCH + 9500)) +0000" git -C "$mw" merge -q --no-ff --no-edit "$merged" >/dev/null
mtip=$(git -C "$mw" rev-parse HEAD)
git worktree remove --force "$mw"
git push -q --force-with-lease="refs/heads/2026.02.1-jethome:$(git ls-remote origin refs/heads/2026.02.1-jethome | awk '{print $1}')" \
	origin "$mtip:refs/heads/2026.02.1-jethome"
t_eq "fixture: merge commit in the series" "$(git rev-list --merges --count "refs/upstream-tags/2026.02.1..$mtip")" "1"
t_run "pin: a series with a merge commit is fatal" 1 "$BR" pin 2026.02.1 --draft "$draft"
t_match "pin: merge commit named" "$T_OUT" "must be linear"

# Manifest validation: a pin without Series: or with a damaged line is fatal.
git tag -a -m $'x\n\nUpstream: 2026.02.1' 2026.02.1-jethome-60 "$merged"
t_run "manifest: no Series: block is fatal" 1 "$BR" manifest 2026.02.1-jethome-60
git tag -a -m $'x\n\nSeries:\napplied '"$merged"$'\nappled deadbeef' 2026.02.1-jethome-61 "$merged"
t_run "manifest: a damaged line is fatal" 1 "$BR" manifest 2026.02.1-jethome-61
git tag -a -m $'x\n\nSeries:' 2026.02.1-jethome-62 "$merged"
t_run "manifest: an empty Series: block is allowed" 0 "$BR" manifest 2026.02.1-jethome-62
t_eq "manifest: empty" "$T_OUT" ""
git tag -d 2026.02.1-jethome-60 2026.02.1-jethome-61 2026.02.1-jethome-62 >/dev/null

printf 'applied %s\nupstreem %s\n' "$merged" "$T_J1" >"$T_ROOT/typo.draft"
t_run "pin: a mistyped draft line is fatal" 1 "$BR" pin 2026.02.1 --draft "$T_ROOT/typo.draft"
t_match "pin: bad line named" "$T_OUT" "bad draft line 2: upstreem"

printf 'applied %s\nupstream %s' "$(git rev-parse "$merged~1")" "$T_J2" >"$T_ROOT/nonl.draft"
git push -q --force-with-lease="refs/heads/2026.02.1-jethome:$(git ls-remote origin refs/heads/2026.02.1-jethome | awk '{print $1}')" \
	origin "$merged~1:refs/heads/2026.02.1-jethome"
t_run "pin: draft without a final newline" 0 "$BR" pin 2026.02.1 --draft "$T_ROOT/nonl.draft"
t_eq "pin: last draft entry kept" "$("$BR" manifest "$(tail -n1 <<<"$T_OUT")" | tail -n1)" "upstream $T_J2"

mkdir -p "$T_ROOT/keep"
mkdir -p "$T_ROOT/outdir"
printf 'keep\n' >"$T_ROOT/outdir/sentinel"
t_run "rebase into a given BR_OUT" 0 env BR_OUT="$T_ROOT/outdir" "$BR" rebase 2026.02.1
t_eq "rebase: other files in BR_OUT kept" "$(cat "$T_ROOT/outdir/sentinel")" "keep"
t_eq "rebase: output written to BR_OUT" "$(cat "$T_ROOT/outdir/status")" "applied"
t_run "rebase: a path-like tag is fatal" 1 "$BR" rebase ../../keep
t_eq "rebase: nothing outside br-out removed" "$([[ -d $T_ROOT/keep ]] && echo kept)" "kept"
t_run "pin: a path-like tag is fatal" 1 "$BR" pin ../x
t_run "source: a path-like tag is fatal" 1 "$BR" source ../x

printf 'applied %s\nupstream %s\n' "$(git rev-parse "$merged~1")" "$(printf '%040d' 7)" >"$T_ROOT/unknown.draft"
t_run "pin: an unknown upstream commit is fatal" 1 "$BR" pin 2026.02.1 --draft "$T_ROOT/unknown.draft"
t_match "pin: unknown commit named" "$T_OUT" "unknown commit 0000000000000000000000000000000000000007"
printf 'applied %s\nsuperseded 2027.02 %s\n' "$(git rev-parse "$merged~1")" "$T_J2" >"$T_ROOT/notag.draft"
t_run "pin: a superseded tag missing upstream is fatal" 1 "$BR" pin 2026.02.1 --draft "$T_ROOT/notag.draft"
t_match "pin: missing tag named" "$T_OUT" "no tag 2027.02 in"

local_only=$(git commit-tree -p "$merged" -m "local only" "$(git rev-parse "$merged^{tree}")")
printf 'applied %s\nupstream %s\n' "$(git rev-parse "$merged~1")" "$local_only" >"$T_ROOT/local.draft"
t_run "pin: an unpublished upstream commit is fatal" 1 "$BR" pin 2026.02.1 --draft "$T_ROOT/local.draft"
t_match "pin: unpublished commit named" "$T_OUT" "commit $local_only is not reachable"

git tag -a -m x 2026.02.1-jethome-08 "$merged"
git push -q origin refs/tags/2026.02.1-jethome-08
t_run "source: a zero-padded pin suffix is ignored, not an error" 0 "$BR" source 2026.02.1
t_eq "source: zero-padded pin not chosen" "$T_OUT" "pin $sup"

# A published pin of the target tag itself is a source candidate.
t_eq "source: the target's own pin" "$("$BR" source 2026.02.1)" "pin $sup"

# An annotated tag on a tree is fatal in verify-tag.
git -C "$T_ROOT/upstream" tag -a -m tree 2026.02.7 'HEAD^{tree}'
t_run "verify-tag: a tag on a tree is fatal" 1 "$BR" verify-tag 2026.02.7
t_match "verify-tag: not a commit" "$T_OUT" "does not point to a commit"

fresh="$T_ROOT/fresh"
git init -q "$fresh"
git -C "$fresh" remote add origin "$T_ROOT/origin.git"
git -C "$fresh" remote add upstream "$T_ROOT/upstream"
t_eq "source in a fresh work repository fetches the pins" "$(cd "$fresh" && "$BR" source 2026.02.3)" "pin $sup"

t_run "source: unreachable origin is fatal, not bootstrap" '!' env BR_ORIGIN="$T_ROOT/missing.git" "$BR" source 2026.02.3
t_run "rebase: superseded tag fetch failure is fatal" '!' env BR_UPSTREAM="$T_ROOT/missing" "$BR" rebase 2026.02.2

t_done
