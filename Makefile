# Checks of the fork maintenance tools; CI runs `make check`.
SHELL_FILES := $(wildcard scripts/*.sh tests/*.sh) tests/fake-gh/gh

.PHONY: check lint test

check: lint test

lint:
	shellcheck -x $(SHELL_FILES)
	actionlint

test:
	tests/run.sh
