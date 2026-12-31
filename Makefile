# Navaja: convenience wrappers around the build scripts.
#
#   make build      build/<name>.app from scratch (Command Line Tools are enough)
#   make run        build, then quit a running copy and open the new one
#   make install    build, then copy it to /Applications
#   make test       unit tests (real XCTest with Xcode, a small stand-in without)
#   make check      lint + tests + x86_64 typecheck + localization keys
#   make clean      remove build artifacts

# Use Xcode.app's toolchain when installed, even if xcode-select still points at
# the Command Line Tools: xcodebuild (test) and SwiftLint's SourceKit need it.
ifneq (,$(wildcard /Applications/Xcode.app))
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
# git hooks inherit SDKROOT for the Command Line Tools SDK from the git shim; with
# Xcode's swiftc that pairs a compiler and an SDK of different Swift versions.
unexport SDKROOT
endif

SWIFT_SOURCES := Crisp/App/*.swift Crisp/Models/*.swift Crisp/Services/*.swift \
                 Crisp/Views/*.swift Crisp/Utilities/*.swift
.DEFAULT_GOAL := help
.PHONY: help build run install test lint loc-check typecheck-x86 check clean

help:
	@sed -n 's/^#   make/  make/p' Makefile

build:
	./scripts/build-app.sh

run: build
	@pkill -TERM -x Navaja && while pgrep -xq Navaja; do sleep 0.1; done; true
	open "build/Navaja.app"

# A Mac shows no warning for an app it built itself.
install: build
	@pkill -TERM -x Navaja && while pgrep -xq Navaja; do sleep 0.1; done; true
	rm -rf /Applications/Navaja.app
	ditto build/Navaja.app /Applications/Navaja.app
	open /Applications/Navaja.app

test:
	./scripts/test.sh

lint:
	@command -v swiftlint >/dev/null || { echo "SwiftLint not installed: brew install swiftlint"; exit 1; }
	swiftlint lint --strict --quiet

# Every key the code uses
# must exist in the String Catalog (missing keys silently fall back to English).
# The export writes every key it extracts into the catalog, so the check would pass
# for a key the committed catalog lacks. Put the file back before checking it.
loc-check:
	xcodegen generate
	mkdir -p build && cp Crisp/Resources/Localizable.xcstrings build/Localizable.xcstrings.orig
	xcodebuild -quiet -exportLocalizations -project Crisp.xcodeproj \
		-localizationPath build/loc CODE_SIGNING_ALLOWED=NO \
		SWIFT_EMIT_LOC_STRINGS=YES; status=$$?; \
		cp build/Localizable.xcstrings.orig Crisp/Resources/Localizable.xcstrings; exit $$status
	python3 scripts/check-localization-keys.py build/loc/en.xcloc \
		Crisp/Resources/Localizable.xcstrings scripts/i18n-missing-allowlist.txt
	python3 scripts/check-format-specifiers.py Crisp/Resources/Localizable.xcstrings

# The release binary is universal, and code that only compiles on arm64 (an
# `#if arch(arm64)` block that a caller outside it depends on, which is how #110
# first failed the hook) breaks the x86_64 slice. Typechecking that slice takes
# seconds where the universal build takes minutes, so it runs on every check.
typecheck-x86:
	swiftc -typecheck -target x86_64-apple-macos14.0 -swift-version 6 \
		-parse-as-library -import-objc-header Crisp/Crisp-Bridging-Header.h \
		$(SWIFT_SOURCES)

# Everything (lint + build + tests + x86_64 slice + localization keys), locally.
check: lint test typecheck-x86 loc-check
	@echo "check passed: lint clean, tests green, x86_64 slice typechecks, localization keys complete"

clean:
	rm -rf build
