# Makefile for the forum skill bundle. The whole point: a single
# entry-point a contributor (or CI) can run before opening a PR.
#
# All commands run from skills/forum/. Top-level repo paths
# (skills/forum/scripts/...) are written relative so this works
# whether you `cd skills/forum && make test` or run from the repo
# root via `make -C skills/forum test`.

.PHONY: test lint check ci help

help:  ## show this help
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	  awk 'BEGIN{FS=":.*?## "}{printf "%-12s %s\n", $$1, $$2}'

test:  ## run the bats suite (no network)
	@command -v bats >/dev/null 2>&1 || \
	  (echo "bats-core not installed. brew install bats-core / apt install bats" && exit 1)
	@command -v jq >/dev/null 2>&1 || \
	  (echo "jq not installed. brew install jq / apt install jq" && exit 1)
	bats tests

lint:  ## bash -n syntax check on every script
	@for f in scripts/*.sh; do \
	  bash -n "$$f" || { echo "syntax error in $$f"; exit 1; }; \
	done
	@echo "scripts/*.sh: syntax OK"

check: lint test  ## lint + test

ci: check  ## what the GitHub Actions workflow runs
