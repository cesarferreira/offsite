# Elsewhere: build, test and package. Wraps scripts/ so there is one way to do each thing.
# Needs Blood 0.0.19 on PATH and Clang 20+ in $$BLOOD_CC (on macOS the Xcode clang is found).
# Pass script options through ARGS, e.g. `make install-daemon ARGS="--chrome /path/to/chrome"`.

ARGS ?=

.DEFAULT_GOAL := help
.PHONY: help all build daemon client test check lint app install-daemon uninstall-daemon clean

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  %-17s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

all: ## Build both binaries and run the unit tests
	scripts/build.sh all

build: daemon client ## Build bin/elsewhered and bin/elsewhere (no tests)

daemon: ## Build bin/elsewhered only (all the Mac mini needs)
	scripts/build.sh daemon

client: ## Build bin/elsewhere only
	scripts/build.sh client

test: ## Run the unit tests
	scripts/build.sh test

check: ## Type-check every package
	blood check

lint: ## Lint every package
	blood lint

app: client ## Wrap the client into dist/Elsewhere.app (ARGS: --addr ssh:HOST, --out DIR)
	scripts/make-app.sh $(ARGS)

install-daemon: daemon ## Install elsewhered as a login service (ARGS: --blood-browser PATH | --chrome PATH ...)
	scripts/install-daemon.sh $(ARGS)

uninstall-daemon: ## Stop and remove the service (keeps ~/.elsewhere)
	scripts/install-daemon.sh --uninstall

clean: ## Remove build outputs (bin/, dist/)
	rm -rf bin dist
