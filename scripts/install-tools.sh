#!/usr/bin/env bash
# Install the pinned lint tools for CI into <dir> (Linux x86_64).
# Versions are at least 7 days old; archives are checked by SHA256.
set -euo pipefail
shopt -s inherit_errexit

dir=${1:?usage: install-tools.sh <dir>}
mkdir -p "$dir"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# fetch <url> <sha256>: download into $tmp and check; stops the script on a mismatch.
fetch() {
	local url=$1 sha=$2
	local out=$tmp/${url##*/}
	curl -fsSL --retry 3 -o "$out" "$url"
	printf '%s  %s\n' "$sha" "$out" | sha256sum -c --quiet -
}

# ShellCheck v0.11.0 (2025-08-04); SHA256 computed from the release asset on 2026-12-06.
fetch https://github.com/koalaman/shellcheck/releases/download/v0.11.0/shellcheck-v0.11.0.linux.x86_64.tar.gz \
	b7af85e41cc99489dcc21d66c6d5f3685138f06d34651e6d34b42ec6d54fe6f6
tar -xzf "$tmp/shellcheck-v0.11.0.linux.x86_64.tar.gz" -C "$tmp"
install -m 0755 "$tmp/shellcheck-v0.11.0/shellcheck" "$dir/shellcheck"

# actionlint v1.7.12 (2026-03-30); SHA256 matches actionlint_1.7.12_checksums.txt.
fetch https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz \
	8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
tar -xzf "$tmp/actionlint_1.7.12_linux_amd64.tar.gz" -C "$tmp" actionlint
install -m 0755 "$tmp/actionlint" "$dir/actionlint"
