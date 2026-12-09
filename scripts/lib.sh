# shellcheck shell=bash
# Common helpers for the fork maintenance scripts. Source, do not execute.

# A failure inside $(...) fails the assignment, so errexit stops the script.
shopt -s inherit_errexit

br_log() { printf '%s\n' "$*" >&2; }

br_die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

# A final upstream release tag: YYYY.MM or YYYY.MM.N (no -rc).
br_is_final_tag() {
	[[ $1 =~ ^[0-9]{4}\.[0-9]{2}(\.[0-9]+)?$ ]]
}

# Release line of a final tag: 2026.02.3 -> 2026.02.
br_line() {
	local t=$1
	printf '%s\n' "${t:0:7}"
}

# Sortable key of a final tag: 2026.02.3 -> 2026022003 style integer.
br_vkey() {
	local t=$1 y m n=0
	y=${t:0:4}
	m=${t:5:2}
	if [[ ${#t} -gt 7 ]]; then
		n=${t:8}
	fi
	printf '%d\n' $((10#$y * 1000000 + 10#$m * 10000 + 10#$n))
}

# True if final tag $1 is not newer than final tag $2.
br_ver_le() {
	(($(br_vkey "$1") <= $(br_vkey "$2")))
}

# Read key=value from a config file without evaluating it.
br_conf() {
	local file=$1 key=$2 line
	while IFS= read -r line || [[ -n $line ]]; do
		line=${line%%#*}
		line=${line%"${line##*[![:space:]]}"}
		[[ $line == "$key="* ]] || continue
		printf '%s\n' "${line#*=}"
		return 0
	done <"$file"
	return 1
}
