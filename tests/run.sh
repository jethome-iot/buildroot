#!/usr/bin/env bash
# Run every tests/*.test.sh; fail if any of them fails.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
failed=0
for t in ./*.test.sh; do
	printf '# %s\n' "$t"
	if ! bash "$t"; then
		failed=1
		printf '# FAILED: %s\n' "$t"
	fi
done
exit "$failed"
