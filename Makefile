SIDRA ?= $(HOME)/.sidra/bin/sidra
CERT_NAME ?= Talus Local Code Signing
CODESIGN_IDENTITY ?= auto
INSTALLER_IDENTITY ?= auto

export MACOSX_DEPLOYMENT_TARGET := 14.0
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

.PHONY: all check macos-app app previews install pkg ios-sim-app ios-app ios-ipa ios-appstore install-ios train-cli site all-targets test clean

all: macos-app ios-sim-app

check:
	cd shared && $(SIDRA) check
	cd macos && $(SIDRA) check
	cd ios-keyboard && $(SIDRA) check
	cd ios-app && $(SIDRA) check
	cd train && $(SIDRA) check
	cd web && $(SIDRA) check

macos-app:
	cd macos && MACOSX_DEPLOYMENT_TARGET=14.0 $(SIDRA) build --target macos-app -o build/Juxu.app
	@id="$$(sh scripts/resolve-codesign-identity.sh "$(CODESIGN_IDENTITY)" "$(CERT_NAME)")"; \
	is_dev_id=0; \
	case "$$id" in \
		"Developer ID Application:"*) is_dev_id=1 ;; \
		*) if security find-identity -v -p codesigning 2>/dev/null | grep -F "$$id" | grep -Fq '"Developer ID Application:'; then is_dev_id=1; fi ;; \
	esac; \
	echo "Signing macos/build/Juxu.app with identity: $$id (hardened_runtime=$$is_dev_id)"; \
	if [ "$$is_dev_id" = "1" ]; then \
		if [ -f macos/build/Juxu.app/Contents/MacOS/mlx.metallib ]; then \
			codesign --force --timestamp --sign "$$id" macos/build/Juxu.app/Contents/MacOS/mlx.metallib; \
		fi; \
		if [ -f macos/build/Juxu.app/Contents/MacOS/juxu-qwen-asr ]; then \
			codesign --force --options runtime --timestamp --sign "$$id" macos/build/Juxu.app/Contents/MacOS/juxu-qwen-asr; \
		fi; \
		codesign --force --options runtime --timestamp --entitlements macos/Juxu.entitlements --sign "$$id" macos/build/Juxu.app; \
	else \
		if [ -f macos/build/Juxu.app/Contents/MacOS/mlx.metallib ]; then \
			codesign --force --sign "$$id" macos/build/Juxu.app/Contents/MacOS/mlx.metallib; \
		fi; \
		if [ -f macos/build/Juxu.app/Contents/MacOS/juxu-qwen-asr ]; then \
			codesign --force --sign "$$id" macos/build/Juxu.app/Contents/MacOS/juxu-qwen-asr; \
		fi; \
		codesign --force --entitlements macos/Juxu.entitlements --sign "$$id" macos/build/Juxu.app; \
	fi; \
	codesign --verify --deep --strict macos/build/Juxu.app

app: macos-app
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
	sh scripts/build-macos-pkg.sh build/Juxu.app "$$ver" "build/Juxu-$$ver-macOS-arm64.pkg" "$(INSTALLER_IDENTITY)"

install: macos-app
	sh scripts/install-macos.sh --local-app macos/build/Juxu.app

ios-sim-app:
	cd ios-keyboard && $(SIDRA) build --target ios-sim-app -o build/JuxuKeyboard.appex
	plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	plutil -replace DTPlatformName -string "iphonesimulator" ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	plutil -replace MinimumOSVersion -string "16.0" ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	plutil -replace JuxuSettingsGroup -string "LBDWT733YM.im.juxu.settings" ios-keyboard/build/JuxuKeyboard.appex/Info.plist
	codesign --force --sign - ios-keyboard/build/JuxuKeyboard.appex
	cd ios-app && $(SIDRA) build --target ios-sim-app -o build/Juxu.app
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
	cd ios-keyboard && $(SIDRA) build --target ios-app -o build/JuxuKeyboard.appex
	rm -rf ios-keyboard/build/JuxuKeyboard-device.appex
	cp -R ios-keyboard/build/JuxuKeyboard.appex ios-keyboard/build/JuxuKeyboard-device.appex
	cd ios-app && $(SIDRA) build --target ios-app -o build/Juxu-device.app
	xcrun actool ios-app/Assets.xcassets --compile ios-app/build/Juxu-device.app --platform iphoneos --minimum-deployment-target 16.0 --app-icon AppIcon --output-partial-info-plist ios-app/build/assetcatalog_generated_info.plist >/dev/null
	codesign --force --sign - ios-app/build/Juxu-device.app

ios-ipa: ios-app
	mkdir -p build/ipa-stage/Payload
	rm -rf build/ipa-stage/Payload/Juxu.app
	cp -R ios-app/build/Juxu-device.app build/ipa-stage/Payload/Juxu.app
	@ver="$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' ios-app/Info.plist)"; \
	rm -f "build/Juxu-$$ver-iOS-arm64.ipa"; \
	(cd build/ipa-stage && zip -qry "../Juxu-$$ver-iOS-arm64.ipa" Payload)

ios-appstore:
	bash scripts/build_ios_appstore.sh

install-ios:
	bash scripts/install_ios.sh

train-cli:
	cd train && MACOSX_DEPLOYMENT_TARGET=14.0 $(SIDRA) build -o build/juxu-train

site:
	cd web && MACOSX_DEPLOYMENT_TARGET=14.0 $(SIDRA) run --no-cache src/build_site.sdr codegen
	cd web && MACOSX_DEPLOYMENT_TARGET=14.0 $(SIDRA) build --target js --no-cache -o ../site/app.mjs
	cd web && MACOSX_DEPLOYMENT_TARGET=14.0 $(SIDRA) run --no-cache src/build_site.sdr render

all-targets: macos-app ios-sim-app ios-app train-cli

test:
	cd shared && $(SIDRA) test
	cd ios-keyboard && $(SIDRA) test
	cd macos && $(SIDRA) test
	cd train && $(SIDRA) test

clean:
	rm -rf build shared/build macos/build ios-keyboard/build ios-app/build train/build
