# Developer commands for Kinetfold. Run `make help` for an overview.
#
# Override the simulator with DESTINATION, for example:
#   make test DESTINATION='platform=iOS Simulator,name=iPhone 17,OS=27.3'

PROJECT     := Kinetfold.xcodeproj
SCHEME      := Kinetfold
BUILD_DIR   := build
DERIVED     := $(BUILD_DIR)/DerivedData
RESULTS     := $(BUILD_DIR)/Results
SOURCES     := Kinetfold KinetfoldTests KinetfoldUITests

# Defaults to an iPhone on the newest installed iOS Simulator runtime.
DESTINATION ?= $(shell scripts/simulator-destination.sh)

XCODEBUILD = $(if $(strip $(DESTINATION)),,$(error No simulator destination found; install an iOS Simulator runtime or set DESTINATION)) \
	xcodebuild \
	-project $(PROJECT) \
	-scheme $(SCHEME) \
	-destination '$(DESTINATION)' \
	-derivedDataPath $(DERIVED) \
	-quiet

.PHONY: help build release-build test ui-test test-all format lint destination clean

help: ## Show this help
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

build: ## Build the app for the simulator
	$(XCODEBUILD) build

# Release configuration for any iOS device, without signing: needs no simulator, no
# certificates, and no Apple account. Catches code that only compiles in Debug (for
# example previews that use the Debug-only sample data). Separate derived data, so it
# does not invalidate the Debug build.
release-build: ## Build the Release configuration for devices, unsigned
	xcodebuild \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-configuration Release \
		-destination 'generic/platform=iOS' \
		-derivedDataPath $(BUILD_DIR)/ReleaseData \
		-quiet \
		build CODE_SIGNING_ALLOWED=NO

test: ## Run the unit tests (Swift Testing)
	@rm -rf $(RESULTS)/UnitTests.xcresult
	$(XCODEBUILD) test -only-testing:KinetfoldTests -resultBundlePath $(RESULTS)/UnitTests.xcresult

ui-test: ## Run the UI tests (XCTest)
	@rm -rf $(RESULTS)/UITests.xcresult
	$(XCODEBUILD) test -only-testing:KinetfoldUITests -resultBundlePath $(RESULTS)/UITests.xcresult

test-all: test ui-test ## Run unit and UI tests

format: ## Format all Swift sources in place
	swift format format --in-place --parallel --recursive $(SOURCES)

lint: ## Check formatting without changing files (fails on any finding)
	swift format lint --strict --parallel --recursive $(SOURCES)

destination: ## Print the simulator destination that would be used
	@echo '$(DESTINATION)'

clean: ## Remove build output
	rm -rf $(BUILD_DIR)
