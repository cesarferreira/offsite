# Offsite: build, test and package. Wraps scripts/ so there is one way to do each thing.
# Needs Blood 0.0.30 on PATH and Clang 20+ in $$BLOOD_CC (on macOS the Xcode clang is found).
# Pass script options through ARGS, e.g. `make install-daemon ARGS="--chrome /path/to/chrome"`.

ARGS ?=
# Where `make install` puts offsite and offsited (PREFIX/bin).
PREFIX ?= $(HOME)/.local

.DEFAULT_GOAL := help
.PHONY: help all build daemon client test check lint app archive release install uninstall install-daemon uninstall-daemon clean

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  %-17s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

all: ## Build both binaries and run the unit tests
	scripts/build.sh all

build: daemon client ## Build bin/offsited and bin/offsite (no tests)

daemon: ## Build bin/offsited only (all the Mac mini needs)
	scripts/build.sh daemon

client: ## Build bin/offsite only
	scripts/build.sh client

test: ## Run the unit tests
	scripts/build.sh test

check: ## Type-check every package
	blood check

lint: ## Lint every package
	blood lint

app: client ## Wrap the client into dist/Offsite.app (ARGS: --addr ssh:HOST, --out DIR)
	scripts/make-app.sh $(ARGS)

archive: ## Build the release archive dist/offsite-OS-ARCH.tar.gz (what the install script downloads)
	scripts/release.sh

release: ## Publish that archive as GitHub release vVERSION (bump version in offsite/ and offsited/package.blood, commit and push first)
	scripts/release.sh --publish

install: build ## Install offsite and offsited into PREFIX/bin (default ~/.local/bin): then `offsite serve` on the server, `offsite client` on the client
	install -d "$(PREFIX)/bin"
	install -m 0755 bin/offsite "$(PREFIX)/bin/offsite"
	install -m 0755 bin/offsited "$(PREFIX)/bin/offsited"
	@echo "installed $(PREFIX)/bin/offsite and $(PREFIX)/bin/offsited"
	@case ":$$PATH:" in *":$(PREFIX)/bin:"*) ;; *) echo "note: $(PREFIX)/bin is not on PATH";; esac

uninstall: ## Remove offsite and offsited from PREFIX/bin (not the service: see uninstall-daemon)
	rm -f "$(PREFIX)/bin/offsite" "$(PREFIX)/bin/offsited"

install-daemon: daemon ## Install bin/offsited as the login service via `offsited serve` (ARGS: --chrome PATH, --port N, ...)
	scripts/install-daemon.sh $(ARGS)

uninstall-daemon: ## Stop and remove the service (keeps ~/.offsite)
	scripts/install-daemon.sh --uninstall

clean: ## Remove build outputs (bin/, dist/)
	rm -rf bin dist
