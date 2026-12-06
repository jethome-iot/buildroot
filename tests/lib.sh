# shellcheck shell=bash
# Test helpers. Source from a *.test.sh file.
# Globals (BR, T_*) are used by the test files.
# shellcheck disable=SC2034

set -euo pipefail

TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TOOLS=$(cd "$TESTS_DIR/.." && pwd)
BR="$TOOLS/scripts/br-rebase.sh"

T_FAILED=0
T_COUNT=0

t_ok() {
	T_COUNT=$((T_COUNT + 1))
	printf 'ok %d - %s\n' "$T_COUNT" "$1"
}

t_fail() {
	T_COUNT=$((T_COUNT + 1))
	T_FAILED=$((T_FAILED + 1))
	printf 'not ok %d - %s\n' "$T_COUNT" "$1"
	[[ -n ${2:-} ]] && printf '#   %s\n' "$2"
	return 0
}

t_eq() {
	if [[ $2 == "$3" ]]; then t_ok "$1"; else t_fail "$1" "expected [$3], got [$2]"; fi
}

t_match() {
	if [[ $2 =~ $3 ]]; then t_ok "$1"; else t_fail "$1" "[$2] does not match /$3/"; fi
}

# t_run <name> <expected-status|!> <command...>: run, keep output in T_OUT.
# "!" expects any non-zero status.
t_run() {
	local name=$1 want=$2 rc=0
	shift 2
	T_OUT=$("$@" 2>&1) || rc=$?
	local pass=0
	if [[ $want == '!' ]]; then
		((rc != 0)) && pass=1
	else
		((rc == want)) && pass=1
	fi
	if ((pass)); then
		t_ok "$name"
	else
		t_fail "$name" "exit $rc, want $want: $T_OUT"
	fi
}

t_done() {
	printf '1..%d\n' "$T_COUNT"
	((T_FAILED == 0))
}

# --- fixture ------------------------------------------------------------------

# Commit and tag dates are fixed; BR_NOW is set far after them.
T_EPOCH=1767225600 # 2026-01-01T00:00:00Z

t_commit() {
	local repo=$1 msg=$2 when=$3
	shift 3
	GIT_AUTHOR_DATE="@$when +0000" GIT_COMMITTER_DATE="@$when +0000" \
		git -C "$repo" commit -q -m "$msg" "$@"
}

t_write() { printf '%s\n' "$3" >"$1/$2"; }

# t_tag <repo> <name> <key fpr|-> <when>: signed tag, or lightweight with "-".
t_tag() {
	local repo=$1 name=$2 key=$3 when=$4
	if [[ $key == - ]]; then
		git -C "$repo" tag "$name"
	else
		GIT_COMMITTER_DATE="@$when +0000" \
			git -C "$repo" -c user.signingkey="$key" tag -s -m "Release $name" "$name"
	fi
}

t_genkey() {
	local uid=$1
	gpg --batch --quiet --passphrase '' --quick-gen-key "$uid" ed25519 sign never 2>/dev/null
	gpg --batch --with-colons --list-keys "$uid" | awk -F: '$1 == "fpr" {print $10; exit}'
}

# Build the fixture in $T_ROOT:
#   upstream/  2026.02 -- 2026.02.1 -- 2026.02.2 (A=2)   branch 2026.02.x
#                 \-- 2026.05 (B=5)                       branch master
#   origin.git 2026.02.x-jethome = 2026.02 + J1 (A=2) + J2 (B=2)
#   work/      remotes origin and upstream
t_fixture() {
	T_ROOT=$(mktemp -d)
	export GNUPGHOME="$T_ROOT/gnupg"
	mkdir -m 700 "$GNUPGHOME"
	export GIT_CONFIG_GLOBAL="$T_ROOT/gitconfig"
	export GIT_CONFIG_NOSYSTEM=1
	git config --global user.name "Test"
	git config --global user.email "test@example.invalid"
	git config --global init.defaultBranch master
	git config --global gpg.program gpg
	T_KEY1=$(t_genkey "Release One <one@example.invalid>")
	T_KEY2=$(t_genkey "Stranger <two@example.invalid>")

	export BR_KEYS_DIR="$T_ROOT/keys"
	mkdir "$BR_KEYS_DIR"
	gpg --batch --armor --export "$T_KEY1" >"$BR_KEYS_DIR/one.asc"
	printf '# test key\n%s\n' "$T_KEY1" >"$BR_KEYS_DIR/fingerprints"

	local up="$T_ROOT/upstream" t=$T_EPOCH
	git init -q "$up"
	mkdir "$up/package"
	t_write "$up" package/a.mk "A_VERSION = 1"
	t_write "$up" package/b.mk "B_VERSION = 1"
	# Stand-in for upstream utils/check-package: records each call and its
	# environment.
	mkdir "$up/utils"
	printf '#!/bin/sh\necho "$*" >>"%s/check-calls"\nenv >"%s/check-env"\n' "$T_ROOT" "$T_ROOT" >"$up/utils/check-package"
	chmod +x "$up/utils/check-package"
	git -C "$up" add -A
	t_commit "$up" "Initial" $t
	t_tag "$up" 2026.02 "$T_KEY1" $((t + 100))
	T_BASE=$(git -C "$up" rev-parse HEAD)

	git -C "$up" switch -q -c 2026.02.x
	t_write "$up" README "fix 1"
	git -C "$up" add -A
	t_commit "$up" "Fix one" $((t + 200))
	t_tag "$up" 2026.02.1 "$T_KEY1" $((t + 300))
	t_write "$up" package/a.mk "A_VERSION = 2"
	t_commit "$up" "package/a: bump to version 2" $((t + 400)) -a
	t_tag "$up" 2026.02.2 "$T_KEY1" $((t + 500))
	t_write "$up" README "fix 3"
	t_commit "$up" "Fix three" $((t + 600)) -a
	t_tag "$up" 2026.02.3 "$T_KEY2" $((t + 700))
	t_write "$up" README "fix 4"
	t_commit "$up" "Fix four" $((t + 800)) -a
	t_tag "$up" 2026.02.4 - 0

	git -C "$up" switch -q master
	t_write "$up" package/b.mk "B_VERSION = 5"
	t_commit "$up" "package/b: bump to version 5" $((t + 900)) -a
	t_tag "$up" 2026.05 "$T_KEY1" $((t + 1000))

	local jh="$T_ROOT/jh"
	git clone -q "$up" "$jh"
	git -C "$jh" switch -q -c 2026.02.x-jethome "$T_BASE"
	t_write "$jh" package/a.mk "A_VERSION = 2"
	t_commit "$jh" "package/a: bump to version 2" $((t + 150)) -a
	T_J1=$(git -C "$jh" rev-parse HEAD)
	t_write "$jh" package/b.mk "B_VERSION = 2"
	t_commit "$jh" "package/b: bump to version 2" $((t + 160)) -a
	T_J2=$(git -C "$jh" rev-parse HEAD)
	git init -q --bare "$T_ROOT/origin.git"
	git -C "$jh" push -q "$T_ROOT/origin.git" 2026.02.x-jethome

	export BR_CONF="$T_ROOT/tracking.conf"
	cat >"$BR_CONF" <<-EOF
		min_age_days=7
		trusted_until=2000-01-01
		bootstrap_branch=2026.02.x-jethome
		bootstrap_base=$T_BASE
	EOF
	export BR_NOW=$((t + 30 * 86400))

	T_WORK="$T_ROOT/work"
	git init -q "$T_WORK"
	git -C "$T_WORK" remote add origin "$T_ROOT/origin.git"
	git -C "$T_WORK" remote add upstream "$up"
	export GIT_COMMITTER_NAME=bot GIT_COMMITTER_EMAIL=bot@example.invalid
}

t_cleanup() {
	gpgconf --kill gpg-agent >/dev/null 2>&1 || true
	rm -rf "$T_ROOT"
}
