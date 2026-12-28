# README for AI Agents (`nameoverflow/juxu`)

This document is the fast-start technical reference for AI coding agents working on, building, or installing **Juxu (句序)**.

## 1. Project Overview & Repository Layout

**Juxu** is an offline Chinese IME for **macOS** (`InputMethodKit`) and **iOS** (`UIInputViewController` keyboard extension + UIKit host app). It drives 9 input schemes (Full Pinyin 26-key / T9, Xiaohe Shuangpin & YinXing, Wubi 86/98/06, Cangjie 3/5/6) on a unified local **Micro-RWKV-7** engine.

- **`shared/` (`juxu_shared`)**: Cross-platform session state, punctuation/spacing rules, Apple Keychain sync (`JuxuSettingsGroup`), and C ABI shim (`csrc/apple_abi.c`).
- **`macos/`**: Native AppKit `InputMethodKit` app (`im.juxu.inputmethod.Juxu`), candidate panel, floating HUD, settings window, and optional local voice input (`helpers/juxu-qwen-asr`).
- **`ios-keyboard/`**: Native UIKit keyboard extension (`JuxuKeyboard.appex`, `im.juxu.app.keyboard`).
- **`ios-app/`**: Native UIKit host app (`Juxu.app`, `im.juxu.app`, embeds `JuxuKeyboard.appex`).
- **`train/`**: Micro-RWKV-7 corpus packing, distillation, and QAT training CLI (`juxu-train`).
- **`resources/`**: Compiled read-only `mmap` dictionaries (`dicts/`), third-party raw tables (`raw-tables/`), icons, and macOS `Info.plist`.
- **Core engine repository**: [`nameoverflow/juxu-core`](https://github.com/nameoverflow/juxu-core) (`juxu_core` dependency — dictionary formats `WBDICT03`/`PYDICT03`/`WBAUX003`, beam search, touch-error model, Micro-RWKV-7 inference).

## 2. Sidra Toolchain & Zero-Hallucination Workflow

Juxu is written in **[Sidra](https://github.com/sidra-lang/sidra.sdr)** (`.sdr`), a statically typed functional-systems language not present in LLM pretraining corpora. **Do not guess syntax or stdlib APIs.** Before editing any `.sdr` file:

1. **Use the pinned Sidra toolchain** (default `~/.sidra/bin/sidra`). Follow the [build instructions](README.md#构建与验证) to build the compiler and Apple runtimes from the commit in [`.sidra-revision`](.sidra-revision).
2. **Read the language guide**: run `sidra guide` — built into the compiler and always synced with the installed version.
3. **Check exact module signatures**: run `sidra doc` (lists modules) and `sidra doc <module>` (e.g. `sidra doc std.str`, `sidra doc juxu_core`) before writing code.
4. **Iterate with fast typechecking**: run `sidra check` (frontend-only, compact 1D errors) inside a package directory, and verify with `make check && make test` across all packages.

## 3. Build, Test & Packaging Commands

Always set `MACOSX_DEPLOYMENT_TARGET=14.0` for macOS builds and `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` when invoking Xcode tools (`xcodebuild`, `simctl`, `devicectl`).

```sh
make check        # Typecheck shared, macos, ios-keyboard, ios-app, train
make test         # Run all Sidra unit & snapshot test suites
make macos-app    # Build & sign macos/build/Juxu.app (arm64-apple-macosx14.0)
make app          # Build Qwen3-ASR helper + full macOS build/Juxu.app
make pkg          # Build macOS installer build/Juxu-*-macOS-arm64.pkg
make install      # Install & register /Library/Input Methods/Juxu.app
make previews     # Render 2x Retina macOS UI previews to build/previews/
make ios-sim-app  # Build iOS Simulator bundle ios-app/build/Juxu.app
make ios-app      # Build iOS device bundle ios-app/build/Juxu-device.app
make install-ios  # Build, sign (1-year paid profile, explicit Keychain group), and install to iPhone
make ios-ipa      # Package sideloadable build/Juxu-*-iOS-arm64.ipa
make train-cli    # Build Micro-RWKV-7 training CLI train/build/juxu-train
```

## 4. Platform Rules & Known Pitfalls

### macOS
- **System install path only**: Install to `/Library/Input Methods/Juxu.app` (`root:staff`, `0775`), never `~/Library/Input Methods/`. On first install, run `Juxu --register-system-cache` as root to refresh `/System/Library/Caches/com.apple.IntlDataCache.le.kbdx`.
- **Quarantine cleanup**: Only strip `com.apple.quarantine`; **never** run `xattr -cr` over signed `Contents/MacOS/mlx.metallib` (it strips code-signature extended attributes).
- **Candidate window**: Pure AppKit single-line layout, `NSPanel` with `animationBehavior = .none` and `.floatingWindow + 2`.

### iOS Keyboard & Host App
- **Fixed keyboard height**: `273pt` portrait (`53pt` candidate bar + `220pt` 4-row keys), `204pt` landscape/iPad (`UILayoutPriority` `999.0`); **never** set `preferredContentSize`.
- **Flat visual style**: Pure flat fills and crisp borders — no drop shadows or gradients on keycaps.
- **Text commit safety**: When replacing inline pre-edit text, commit atomically via `setMarkedText(committed, ...)` + `unmarkText()`, and schedule any remaining pre-edit on the next main RunLoop tick. Guard against `nil` `documentIdentifier` during focus transitions.

### iOS Device Resigning & Installation (from `.ipa` or `make ios-app`)
For one-command local build, formal signing (`im.juxu.app` + `im.juxu.app.keyboard` with 1-year paid profile and explicit `LBDWT733YM.im.juxu.settings` Keychain Access Group), and installation onto a paired iPhone/iPad:
```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/install_ios.sh
```
Or when manually resigning a downloaded `Juxu-*-iOS-arm64.ipa`:
1. Obtain `Payload/Juxu.app` by downloading the latest `Juxu-*-iOS-arm64.ipa` from `https://github.com/nameoverflow/juxu/releases/latest` (or build locally via `make ios-app` → `ios-app/build/Juxu-device.app`).
2. Discover the user's `Apple Development` signing identity, `<TEAM_ID>`, and target device (`xcrun devicectl list devices`).
3. Assign unique Bundle IDs and embed matching personal `.mobileprovision` profiles for both `Juxu.app` and `PlugIns/JuxuKeyboard.appex`.
4. **CRITICAL — Keychain Access Group (`-34018` pitfall)**: Do **NOT** copy wildcard `keychain-access-groups: ["<TEAM_ID>.*"]` verbatim from `.mobileprovision` (iOS `securityd` requires exact string matching and returns `-34018` `errSecMissingEntitlement`). Set explicit `["<TEAM_ID>.im.juxu.settings"]` in both signing entitlements **and** set `JuxuSettingsGroup` to `<TEAM_ID>.im.juxu.settings` in both `Info.plist` files.
5. Sign `PlugIns/JuxuKeyboard.appex` first, then sign `Juxu.app`, then install with `xcrun devicectl device install app --device <DEVICE_ID> <PATH_TO_JUXU_APP>`.

### Engine & Model Invariants (`juxu-core` / `train/`)
- Keep `Micro-RWKV-7` scheme-agnostic (no scheme-specific heads or supervision terms).
- Never introduce hardcoded function-word blacklists or manual English/casing whitelists; keep scoring unified in probability space.

## 5. Local Diagnostic Logs & Privacy-First Issue Reporting

Juxu includes an opt-in local diagnostic logging feature for debugging ranking, segmentation, typo-correction, and touch-offset issues:
- **macOS**: `~/Library/Application Support/Juxu/eval_log.jsonl` (plus rotated `eval_log.prev.jsonl`), toggled in Preferences (**记录输入与选词诊断日志**).
- **iOS**: Stored locally in Keychain (`eval-log-ring`) and exported via the host app as `juxu_ios_eval_log.jsonl`.

**Mandatory privacy protocol when analyzing logs for issue reports:**
1. **Informed consent before reading**: Always state the exact log file path and purpose and obtain explicit user approval before reading any diagnostic log.
2. **User privacy review before submission**: Show the extracted log snippets and reproduction cases to the user first and ask them to confirm whether the content contains private information and whether they consent to uploading it.
3. **Redact on request**: If the user flags private information or declines uploading the raw snippet, redact sensitive details or construct an equivalent anonymized reproduction case, and get explicit user confirmation again before creating a GitHub Issue or sharing externally.

## 6. Licensing Notes

- Repository source code is licensed under **[WTFPL v2](LICENSE)**.
- `resources/raw-tables/` and derived binary dictionaries in `resources/dicts/` retain their respective upstream licenses (`GPL-3.0`, `LGPL-3.0`, `Apache-2.0`, `MIT`) — see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
