BIN := dockbar
SRC := $(wildcard Sources/dockbar/*.swift)
ARCH := $(shell uname -m)
PREFIX := $(HOME)/bin
VERSION := $(shell sed -n 's/^let version = "\(.*\)"/\1/p' Sources/dockbar/main.swift)

.PHONY: build install release clean

build:
	swiftc -O -swift-version 5 -target $(ARCH)-apple-macos14.0 -o $(BIN) $(SRC)
	codesign --force --sign - --identifier dev.dockbar $(BIN)

install: build
	mkdir -p $(PREFIX)
	cp $(BIN) $(PREFIX)/$(BIN)
	codesign --force --sign - --identifier dev.dockbar $(PREFIX)/$(BIN)
	@echo "Installed to $(PREFIX)/$(BIN)."
	@echo "Next: $(PREFIX)/$(BIN) install   (add --hide-dock to auto-hide the Dock)"

# Universal (Apple Silicon + Intel) download for GitHub Releases: dist/dockbar-<version>.zip
release:
	rm -rf dist
	mkdir -p dist/dockbar-$(VERSION)
	swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -o dist/dockbar-arm64 $(SRC)
	swiftc -O -swift-version 5 -target x86_64-apple-macos14.0 -o dist/dockbar-x86_64 $(SRC)
	lipo -create -output dist/dockbar-$(VERSION)/$(BIN) dist/dockbar-arm64 dist/dockbar-x86_64
	codesign --force --sign - --identifier dev.dockbar dist/dockbar-$(VERSION)/$(BIN)
	cp packaging/install.sh LICENSE README.md dist/dockbar-$(VERSION)/
	cd dist && zip -qr dockbar-$(VERSION).zip dockbar-$(VERSION)
	@echo "Built dist/dockbar-$(VERSION).zip"
	@shasum -a 256 dist/dockbar-$(VERSION).zip

clean:
	rm -rf $(BIN) dist
