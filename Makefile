.PHONY: setup setup-tools doctor format format-check lint lint-fix build run dev-install switch way-back compare compare-record icons test-dev-tools test-shards energy-profile test-skylight-live verify check check-tool-versions check-swiftformat-version check-swiftlint-version hooks

include Scripts/dev-tools.env

DEV_TOOLS := $(if $(OMNIWM_DEV_TOOLS),$(OMNIWM_DEV_TOOLS),$(CURDIR)/.cache/tools)
SWIFTFORMAT := $(DEV_TOOLS)/bin/swiftformat
SWIFTLINT := $(DEV_TOOLS)/bin/swiftlint
SWIFT := $(or $(SWIFTLY_HOME_DIR),$(HOME)/.swiftly)/bin/swift

setup:
	./Scripts/fetch-tools.sh all

setup-tools:
	./Scripts/fetch-tools.sh tools

doctor:
	./Scripts/doctor.sh

hooks:
	git config core.hooksPath .githooks

check-swiftformat-version:
	@actual="$$("$(SWIFTFORMAT)" --version 2>/dev/null || true)"; if [ "$$actual" != "$(SWIFTFORMAT_VERSION)" ]; then echo "error: SwiftFormat $(SWIFTFORMAT_VERSION) required; found $${actual:-missing}" >&2; exit 1; fi

check-swiftlint-version:
	@actual="$$("$(SWIFTLINT)" version 2>/dev/null || true)"; if [ "$$actual" != "$(SWIFTLINT_VERSION)" ]; then echo "error: SwiftLint $(SWIFTLINT_VERSION) required; found $${actual:-missing}" >&2; exit 1; fi

check-tool-versions: check-swiftformat-version check-swiftlint-version

format: check-swiftformat-version
	"$(SWIFTFORMAT)" .

format-check: check-swiftformat-version
	"$(SWIFTFORMAT)" --lint .

lint: check-swiftlint-version
	"$(SWIFTLINT)" lint

lint-fix: check-tool-versions
	"$(SWIFTFORMAT)" .
	"$(SWIFTLINT)" lint --fix || true
	"$(SWIFTFORMAT)" .
	"$(SWIFTLINT)" lint

build:
	"$(SWIFT)" build --arch arm64

run: dev-install

dev-install:
	./Scripts/omniwm-dev.sh install

switch:
	./Scripts/omniwm-dev.sh switch

compare-record:
	python3 Scripts/compare/compare.py record $(if $(APP),--app "$(APP)")

compare:
	python3 Scripts/compare/compare.py compare $(if $(APP),--app "$(APP)") $(ARGS)

icons:
	mkdir -p .cache
	xcrun swiftc -o .cache/generate-icons Scripts/generate-icons.swift
	./.cache/generate-icons

way-back:
	mkdir -p "$(HOME)/.local/bin"
	install -m 755 Scripts/way-back.sh "$(HOME)/.local/bin/omnipages-way-back"
	@echo "Run it from a macOS Shortcut with: $(HOME)/.local/bin/omnipages-way-back"

test-dev-tools:
	python3 Scripts/test_tools.py

test-shards:
	PATH="$(DEV_TOOLS)/bin:$$PATH" python3 Scripts/test_shards.py --swift "$(SWIFT)"$(if $(SHARDS), --shards $(SHARDS))

energy-profile:
	./Scripts/energy-profile.sh

test-skylight-live:
	OMNIWM_LIVE_CHECKS=1 "$(SWIFT)" test --filter SkyLightNativeSpaceInventoryLiveTests/testLiveTransactionMoveIsObservedThroughWindowServerBounds

verify: format-check lint build

check: verify
