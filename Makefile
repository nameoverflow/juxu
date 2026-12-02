GEISHA ?= $(HOME)/.geisha/bin/geisha
CERT_NAME ?= Talus Local Code Signing
CODESIGN_IDENTITY ?= auto

export MACOSX_DEPLOYMENT_TARGET := 14.0
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

QWEN_HELPER = build/qwen/release/juxu-qwen-asr
QWEN_SOURCES = helpers/juxu-qwen-asr/Package.swift $(wildcard helpers/juxu-qwen-asr/src/*.swift) $(wildcard helpers/juxu-qwen-asr/src/vendor/*.swift)

.PHONY: all check macos-app app qwen-helper previews install pkg ios-sim-app ios-app ios-ipa train-cli all-targets test clean

all: macos-app ios-sim-app

check:
	cd shared && $(GEISHA) check
	cd macos && $(GEISHA) check
	cd ios-keyboard && $(GEISHA) check
	cd ios-app && $(GEISHA) check
	cd train && $(GEISHA) check

qwen-helper: $(QWEN_HELPER)

$(QWEN_HELPER): $(QWEN_SOURCES) scripts/build-qwen-helper.sh
	sh scripts/build-qwen-helper.sh

macos-app:
	cd macos && MACOSX_DEPLOYMENT_TARGET=14.0 $(GEISHA) build --target macos-app -o build/Juxu.app
	@if [ -f "$(QWEN_HELPER)" ] && [ -f "build/qwen/release/mlx.metallib" ]; then \
	  cp "$(QWEN_HELPER)" build/qwen/release/mlx.metallib macos/build/Juxu.app/Contents/MacOS/; \
	fi
	@id="$$(sh scripts/resolve-codesign-identity.sh "$(CODESIGN_IDENTITY)" "$(CERT_NAME)")"; \
	echo "Signing macos/build/Juxu.app with identity: $$id"; \
	if [ -f macos/build/Juxu.app/Contents/MacOS/mlx.metallib ]; then \
	  codesign --force --sign "$$id" macos/build/Juxu.app/Contents/MacOS/mlx.metallib; \
	fi; \
	if [ -f macos/build/Juxu.app/Contents/MacOS/juxu-qwen-asr ]; then \
	  codesign --force --sign "$$id" macos/build/Juxu.app/Contents/MacOS/juxu-qwen-asr; \
	fi; \
	codesign --force --deep --sign "$$id" macos/build/Juxu.app

app: qwen-helper macos-app
	mkdir -p build
	rm -rf build/Juxu.app
	cp -R macos/build/Juxu.app build/Juxu.app

previews: macos-app
	mkdir -p build/previews
	./macos/build/Juxu.app/Contents/MacOS/Juxu --render-previews build/previews

pkg: app
	chmod +x scripts/build-macos-pkg.sh
	mkdir -p build
	@ver="$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' resources/Info.plist)"; \
	sh scripts/build-macos-pkg.sh build/Juxu.app "$$ver" "build/Juxu-$$ver-macOS-arm64.pkg"

install: macos-app
	sh scripts/install-macos.sh --local-app macos/build/Juxu.app

ios-sim-app:
	cd ios-keyboard && $(GEISHA) build --target ios-sim-app -o build/JuxuKeyboard.appex
	plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	plutil -replace DTPlatformName -string "iphonesimulator" ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	plutil -replace MinimumOSVersion -string "16.0" ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	plutil -replace JuxuSettingsGroup -string "LBDWT733YM.im.juxu.settings" ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	codesign --force --sign - ios-keyboard/build/JuxuKeyboard.appex
	cd ios-app && $(GEISHA) build --target ios-sim-app -o build/Juxu.app
	plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' ios-app/build/Juxu.app/PlugIns/JuxuKeyboard.appex/Info.plist
	plutil -replace DTPlatformName -string "iphonesimulator" ios-app/build/Juxu.app/PlugIns/JuxuKeyboard.appex/Info.plist
	plutil -replace MinimumOSVersion -string "16.0" ios-app/build/Juxu.app/PlugIns/JuxuKeyboard.appex/Info.plist
	plutil -replace JuxuSettingsGroup -string "LBDWT733YM.im.juxu.settings" ios-app/build/Juxu.app/PlugIns/JuxuKeyboard.appex/Info.plist
	plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' ios-app/build/Juxu.app/Info.plist
	plutil -replace DTPlatformName -string "iphonesimulator" ios-app/build/Juxu.app/Info.plist
	plutil -replace MinimumOSVersion -string "16.0" ios-app/build/Juxu.app/Info.plist
	plutil -replace JuxuSettingsGroup -string "LBDWT733YM.im.juxu.settings" ios-app/build/Juxu.app/Info.plist
	codesign --force --sign - ios-app/build/Juxu.app/PlugIns/JuxuKeyboard.appex
	codesign --force --sign - ios-app/build/Juxu.app

ios-app:
	cd ios-keyboard && $(GEISHA) build --target ios-app -o build/JuxuKeyboard.appex
	cp -R ios-keyboard/build/JuxuKeyboard.appex ios-keyboard/build/JuxuKeyboard-device.appex
	cd ios-app && $(GEISHA) build --target ios-app -o build/Juxu-device.app

ios-ipa: ios-app
	mkdir -p build/ipa-stage/Payload
	rm -rf build/ipa-stage/Payload/Juxu.app
	cp -R ios-app/build/Juxu-device.app build/ipa-stage/Payload/Juxu.app
	@ver="$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' ios-app/Info.plist)"; \
	rm -f "build/Juxu-$$ver-iOS-arm64.ipa"; \
	(cd build/ipa-stage && zip -qry "../Juxu-$$ver-iOS-arm64.ipa" Payload)

train-cli:
	cd train && MACOSX_DEPLOYMENT_TARGET=14.0 $(GEISHA) build -o build/juxu-train

all-targets: macos-app ios-sim-app ios-app train-cli

test:
	cd shared && $(GEISHA) test
	cd ios-keyboard && $(GEISHA) test
	cd macos && $(GEISHA) test
	cd train && $(GEISHA) test

clean:
	rm -rf build shared/build macos/build ios-keyboard/build ios-app/build train/build
