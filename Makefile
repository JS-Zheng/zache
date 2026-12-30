.PHONY: test-deps test test-fast test-contract test-matrix bench

test-deps:
	git submodule update --init --checkout tests/deps

test:
	tests/run

# In seconds: the rule tables and the code's own rules.
test-fast:
	tests/run tests/unit/rules.bats tests/unit/code_rules.bats

# What zache promises, by nothing inside it.
test-contract:
	tests/run tests/contract

# make test-matrix ZSHS="/bin/zsh /usr/local/bin/zsh"
ZSHS ?= zsh
test-matrix:
	@for z in $(ZSHS); do \
		z=$$(ZSH_TEST_BIN=$$z tests/lib/zsh_test_bin) || exit 1; \
		echo "== $$z: $$($$z --version)"; \
		ZSH_TEST_BIN=$$z tests/run || exit 1; \
	done

bench:
	tests/bench/hit
