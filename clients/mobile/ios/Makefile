SHELL := /bin/bash

# Bramble fork (Windshift) iOS build helpers, mirroring windshift-core/ios/WindshiftiOS.
# The Xcode project is committed (Capacitor), not generated, so there is no `generate`.

REPO := $(shell git rev-parse --show-toplevel)
SCHEME := App

.PHONY: help prepare open archive testflight upload-testflight clean

export BUILD_NUMBER ARCHIVE

help:
	@echo "Targets:"
	@echo "  make prepare          Build the web bundle + native FFI libs, then cap sync ios"
	@echo "  make open             Open the Xcode project"
	@echo "  make testflight       Auto-number, build the pre-chain, archive, and upload"
	@echo "  make upload-testflight ARCHIVE=/path/to/Bramble.xcarchive"
	@echo "  make clean            Remove generated build output"

prepare:
	cd "$(REPO)" && pnpm core:build && pnpm ffi:build:ios
	cd "$(REPO)/clients/mobile" && npx cap sync ios

open:
	open App/App.xcodeproj

testflight:
	bash scripts/upload-testflight.sh --archive-and-upload "$${BUILD_NUMBER:-}"

upload-testflight:
	bash scripts/upload-testflight.sh "$${ARCHIVE}"

clean:
	rm -rf App/output
