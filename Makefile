.PHONY: test build install dist clean verify

APP := build/Loupe.app
DIST_DIR := build/dist
INSTALL_DIR ?= $(HOME)/Applications
CLT_DIR := /Library/Developer/CommandLineTools
CLT_TESTING_PLUGINS := $(CLT_DIR)/usr/lib/swift/host/plugins/testing

test:
	@EXTRA_FLAGS=""; \
	if [ "$$(xcode-select -p 2>/dev/null)" = "$(CLT_DIR)" ] && [ -f "$(CLT_TESTING_PLUGINS)/libTestingMacros.dylib" ]; then \
		EXTRA_FLAGS="-Xswiftc -plugin-path -Xswiftc $(CLT_TESTING_PLUGINS)"; \
	fi; \
	swift test $$EXTRA_FLAGS

build:
	./App/build.sh

install: build
	@if [ -z "$(INSTALL_DIR)" ] || [ "$(INSTALL_DIR)" = "/" ]; then \
		echo "Error: invalid INSTALL_DIR='$(INSTALL_DIR)'" >&2; exit 1; \
	fi
	@mkdir -p "$(INSTALL_DIR)"
	@if pgrep -x Loupe >/dev/null 2>&1; then \
		echo "Stopping running Loupe instance before install..."; \
		pkill -TERM -x Loupe || true; \
		for i in 1 2 3 4 5 6 7 8 9 10; do \
			pgrep -x Loupe >/dev/null 2>&1 || break; \
			sleep 0.2; \
		done; \
		if pgrep -x Loupe >/dev/null 2>&1; then \
			echo "Error: Loupe is still running; quit it before installing." >&2; exit 1; \
		fi; \
	fi
	@STAGE="$$(mktemp -d "$(INSTALL_DIR)/.Loupe.install.XXXXXX")"; \
	trap 'rm -rf "$$STAGE"' EXIT; \
	ditto "$(APP)" "$$STAGE/Loupe.app"; \
	rm -rf "$(INSTALL_DIR)/Loupe.app"; \
	mv "$$STAGE/Loupe.app" "$(INSTALL_DIR)/Loupe.app"
	@echo "Installed to $(INSTALL_DIR)/Loupe.app"

verify: test build

dist: build
	./App/dist.sh

clean:
	rm -rf build .build
