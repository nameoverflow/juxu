#!/usr/bin/env bash
# 句序 (Juxu) iOS App Store / TestFlight Distribution 打包、合规校验与上传脚本
#
# 功能:
#   1. 自动查找 Apple Distribution 证书 (Team LBDWT733YM) 与两份 App Store Distribution 描述文件:
#        - Host App:           im.juxu.app
#        - Keyboard Extension: im.juxu.app.keyboard
#   2. 编译 iOS 真机产物 + 汇编 Assets.xcassets (生成含 1024x1024 无透明通道图标的 Assets.car)
#   3. 补齐 App Store 必需 Info.plist 元数据 (DT*, MinimumOSVersion, ITSAppUsesNonExemptEncryption=false)
#      并强制宿主与键盘扩展版本号/构建号一致
#   4. 嵌入正式 App Store 描述文件与显式 Keychain Access Group (LBDWT733YM.im.juxu.settings) 并 Distribution 签名
#   5. 严格本地合规校验 (签名、权限、PrivacyInfo.xcprivacy、Assets.car、无透明通道图标、版本号一致性)
#   6. 打包标准 App Store .ipa，可选调用 xcrun altool --validate-app 或 --upload-app
#
# 用法:
#   bash scripts/build_ios_appstore.sh
#   bash scripts/build_ios_appstore.sh --validate --api-key 8W27FV827X --api-issuer <ISSUER_UUID>
#   bash scripts/build_ios_appstore.sh --upload   --api-key 8W27FV827X --api-issuer <ISSUER_UUID>
#   bash scripts/build_ios_appstore.sh --app-profile /path/to/app.mobileprovision --ext-profile /path/to/ext.mobileprovision
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"

TEAM_ID="${JUXU_TEAM_ID:-LBDWT733YM}"
APP_BUNDLE_ID="${JUXU_APP_BUNDLE_ID:-im.juxu.app}"
EXT_BUNDLE_ID="${JUXU_EXT_BUNDLE_ID:-im.juxu.app.keyboard}"
SETTINGS_GROUP="${JUXU_SETTINGS_GROUP:-}"
SIGN_ID="${JUXU_APPSTORE_SIGN_IDENTITY:-}"
APP_PROFILE_OVERRIDE="${JUXU_APPSTORE_APP_PROFILE:-}"
EXT_PROFILE_OVERRIDE="${JUXU_APPSTORE_EXT_PROFILE:-}"
VERSION_OVERRIDE=""
BUILD_OVERRIDE=""
OUTPUT_IPA=""
SKIP_BUILD=0
DO_VALIDATE=0
DO_UPLOAD=0
API_KEY_ID="${ASC_API_KEY_ID:-}"
API_ISSUER_ID="${ASC_API_ISSUER_ID:-}"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --team)
            TEAM_ID="${2:?--team requires a Team ID}"
            shift 2
            ;;
        --app-id)
            APP_BUNDLE_ID="${2:?--app-id requires a bundle identifier}"
            shift 2
            ;;
        --ext-id)
            EXT_BUNDLE_ID="${2:?--ext-id requires a bundle identifier}"
            shift 2
            ;;
        --settings-group)
            SETTINGS_GROUP="${2:?--settings-group requires a Keychain access group}"
            shift 2
            ;;
        --identity)
            SIGN_ID="${2:?--identity requires a codesign identity}"
            shift 2
            ;;
        --app-profile)
            APP_PROFILE_OVERRIDE="${2:?--app-profile requires a .mobileprovision path}"
            shift 2
            ;;
        --ext-profile)
            EXT_PROFILE_OVERRIDE="${2:?--ext-profile requires a .mobileprovision path}"
            shift 2
            ;;
        --version)
            VERSION_OVERRIDE="${2:?--version requires CFBundleShortVersionString}"
            shift 2
            ;;
        --build)
            BUILD_OVERRIDE="${2:?--build requires CFBundleVersion}"
            shift 2
            ;;
        --output|-o)
            OUTPUT_IPA="${2:?--output requires an .ipa output path}"
            shift 2
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --validate)
            DO_VALIDATE=1
            shift
            ;;
        --upload)
            DO_UPLOAD=1
            shift
            ;;
        --api-key)
            API_KEY_ID="${2:?--api-key requires an App Store Connect API Key ID}"
            shift 2
            ;;
        --api-issuer)
            API_ISSUER_ID="${2:?--api-issuer requires an App Store Connect Issuer ID}"
            shift 2
            ;;
        -h|--help)
            sed -n '2,22p' "$0"
            exit 0
            ;;
        *)
            echo "error: unknown option: $1" >&2
            exit 1
            ;;
    esac
done

if [ -z "$SETTINGS_GROUP" ]; then
    SETTINGS_GROUP="${TEAM_ID}.im.juxu.settings"
fi

case "$SETTINGS_GROUP" in
    *"*"*)
        echo "error: JuxuSettingsGroup must be an explicit Keychain Access Group (got wildcard '$SETTINGS_GROUP')." >&2
        exit 1
        ;;
esac

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/juxu-ios-appstore.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Resolve Apple Distribution signing identity matching TEAM_ID
if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(python3 - "$TEAM_ID" <<'PY'
import re, subprocess, sys
team_id = sys.argv[1]
valid_out = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"], text=True)
identities = re.findall(r'\b([0-9A-F]{40})\b\s+"([^"]+)"', valid_out)
dist_hashes = [
    h for h, name in identities
    if name.startswith("Apple Distribution:") or name.startswith("iPhone Distribution:")
]
if not dist_hashes:
    sys.exit(1)

pem_all = subprocess.check_output(["security", "find-certificate", "-a", "-Z", "-p"], text=True)
chunks = re.split(r'(?=SHA-256 hash:)', pem_all)
cert_by_sha1 = {}
for c in chunks:
    m1 = re.search(r'SHA-1 hash:\s*([0-9A-F]{40})', c)
    mp = re.search(r'(-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----)', c, re.S)
    if m1 and mp:
        cert_by_sha1[m1.group(1)] = mp.group(1)

for h in dist_hashes:
    pem = cert_by_sha1.get(h)
    if not pem:
        continue
    subj = subprocess.check_output(["openssl", "x509", "-noout", "-subject"], input=pem, text=True)
    if f"OU={team_id}" in subj or f"OU = {team_id}" in subj:
        print(h)
        sys.exit(0)

print(dist_hashes[0])
PY
)" || {
        echo "error: no valid 'Apple Distribution' signing identity found in keychain for team ${TEAM_ID}." >&2
        echo "hint: create/download an 'Apple Distribution' certificate in Apple Developer Portal and import it into login.keychain." >&2
        exit 1
    }
fi

SIGN_LABEL="$(security find-identity -v -p codesigning | grep -F "$SIGN_ID" | head -n 1 | sed 's/^[[:space:]]*//')"
echo "==> Distribution Identity: ${SIGN_LABEL:-$SIGN_ID}"

# 2. Locate and strictly validate App Store Distribution Provisioning Profiles
PROF_META="$TMP_DIR/appstore_profiles.json"
python3 - "$TEAM_ID" "$SIGN_ID" "$APP_BUNDLE_ID" "$EXT_BUNDLE_ID" "$APP_PROFILE_OVERRIDE" "$EXT_PROFILE_OVERRIDE" "$PROF_META" <<'PY'
import datetime, glob, hashlib, json, os, plistlib, subprocess, sys

team_id, sign_sha1, app_bid, ext_bid, app_override, ext_override, out_json = sys.argv[1:8]
sign_sha1 = sign_sha1.upper()
now = datetime.datetime.now(datetime.timezone.utc)

def load_profile(path):
    if not path or not os.path.isfile(path):
        return None
    try:
        raw = subprocess.check_output(["security", "cms", "-D", "-i", path], stderr=subprocess.DEVNULL)
        pl = plistlib.loads(raw)
    except Exception:
        return None
    teams = pl.get("TeamIdentifier", [])
    if team_id not in teams:
        return None
    exp = pl.get("ExpirationDate")
    if not exp:
        return None
    if exp.tzinfo is None:
        exp = exp.replace(tzinfo=datetime.timezone.utc)
    if exp <= now:
        return None
    # App Store Distribution profiles must NOT list ProvisionedDevices and must NOT allow get-task-allow
    if pl.get("ProvisionedDevices") or pl.get("ProvisionsAllDevices"):
        return None
    ent = pl.get("Entitlements", {})
    if ent.get("get-task-allow", False):
        return None
    cert_sha1s = {hashlib.sha1(c).hexdigest().upper() for c in pl.get("DeveloperCertificates", [])}
    if len(sign_sha1) == 40 and sign_sha1 not in cert_sha1s:
        return None
    return {
        "path": path,
        "uuid": pl.get("UUID", ""),
        "name": pl.get("Name", ""),
        "app_id": ent.get("application-identifier", ""),
        "expires": exp.isoformat(),
        "exp_ts": exp.timestamp(),
        "beta_reports_active": bool(ent.get("beta-reports-active", False)),
    }

search_dirs = [
    os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
    os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"),
]

candidates = []
for d in search_dirs:
    if not os.path.isdir(d):
        continue
    for path in sorted(glob.glob(os.path.join(d, "*.mobileprovision"))):
        p = load_profile(path)
        if p:
            candidates.append(p)

def resolve_exact(bundle_id, override_path):
    full_id = f"{team_id}.{bundle_id}"
    if override_path:
        p = load_profile(override_path)
        if not p:
            raise SystemExit(
                f"error: explicit profile '{override_path}' is invalid, expired, not App Store Distribution, "
                f"or does not include certificate {sign_sha1}."
            )
        if p["app_id"] != full_id:
            raise SystemExit(
                f"error: explicit profile '{override_path}' has application-identifier '{p['app_id']}', "
                f"expected '{full_id}'."
            )
        return p
    matches = [p for p in candidates if p["app_id"] == full_id]
    if not matches:
        return None
    matches.sort(key=lambda x: x["exp_ts"], reverse=True)
    return matches[0]

app_prof = resolve_exact(app_bid, app_override)
ext_prof = resolve_exact(ext_bid, ext_override)

missing = []
if not app_prof:
    missing.append(app_bid)
if not ext_prof:
    missing.append(ext_bid)

if missing:
    print("error: missing App Store Distribution Provisioning Profile(s) for:", file=sys.stderr)
    for bid in missing:
        print(f"  - {team_id}.{bid} (type: App Store Connect / IOS_APP_STORE)", file=sys.stderr)
    print("\nTo fix:", file=sys.stderr)
    print("  1. Open https://developer.apple.com/account/resources/profiles/list", file=sys.stderr)
    print("  2. Click '+' -> Distribution -> 'App Store Connect' -> select Bundle ID -> select 'Apple Distribution' cert -> Generate & Download.", file=sys.stderr)
    print("  3. Double-click each downloaded .mobileprovision (or copy into ~/Library/Developer/Xcode/UserData/Provisioning Profiles/)", file=sys.stderr)
    print("     or pass --app-profile <path> --ext-profile <path>.", file=sys.stderr)
    sys.exit(1)

with open(out_json, "w", encoding="utf-8") as f:
    json.dump({"app": app_prof, "ext": ext_prof}, f, indent=2)

for role, bid, p in [("Host App", app_bid, app_prof), ("Keyboard Ext", ext_bid, ext_prof)]:
    print(
        f"==> App Store Profile [{role} ({bid})]: {p['name']} "
        f"(UUID={p['uuid']}, Expires={p['expires']}, beta-reports-active={p['beta_reports_active']})"
    )
PY

APP_PROFILE_PATH="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["app"]["path"])' "$PROF_META")"
EXT_PROFILE_PATH="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ext"]["path"])' "$PROF_META")"
APP_BETA_REPORTS="$(python3 -c 'import json,sys; print("true" if json.load(open(sys.argv[1]))["app"]["beta_reports_active"] else "false")' "$PROF_META")"
EXT_BETA_REPORTS="$(python3 -c 'import json,sys; print("true" if json.load(open(sys.argv[1]))["ext"]["beta_reports_active"] else "false")' "$PROF_META")"

# 3. Build iOS device bundles unless --skip-build
if [ "$SKIP_BUILD" = "0" ]; then
    echo "==> Building iOS device bundles (make ios-app)..."
    make -C "$REPO_ROOT" ios-app
fi

SRC_APP="$REPO_ROOT/ios-app/build/Juxu-device.app"
if [ ! -d "$SRC_APP" ] || [ ! -d "$SRC_APP/PlugIns/JuxuKeyboard.appex" ]; then
    echo "error: built iOS bundle not found at $SRC_APP (or missing PlugIns/JuxuKeyboard.appex)" >&2
    exit 1
fi

# 4. Stage Payload/Juxu.app
STAGE_ROOT="$REPO_ROOT/build/ios-appstore"
SIGNED_APP="$STAGE_ROOT/Payload/Juxu.app"
SIGNED_EXT="$SIGNED_APP/PlugIns/JuxuKeyboard.appex"
rm -rf "$STAGE_ROOT"
mkdir -p "$STAGE_ROOT/Payload"
cp -R "$SRC_APP" "$SIGNED_APP"

# Ensure PrivacyInfo.xcprivacy is bundled in both host app and keyboard extension
cp "$REPO_ROOT/ios-app/PrivacyInfo.xcprivacy" "$SIGNED_APP/PrivacyInfo.xcprivacy"
cp "$REPO_ROOT/ios-keyboard/PrivacyInfo.xcprivacy" "$SIGNED_EXT/PrivacyInfo.xcprivacy"

# Compile Assets.xcassets -> Assets.car + partial Info.plist (AppIcon 1024x1024 opaque)
AC_PLIST="$TMP_DIR/assetcatalog_generated_info.plist"
echo "==> Compiling ios-app/Assets.xcassets via actool..."
xcrun actool "$REPO_ROOT/ios-app/Assets.xcassets" \
    --compile "$SIGNED_APP" \
    --platform iphoneos \
    --minimum-deployment-target 16.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$AC_PLIST" >/dev/null

# 5. Populate required App Store Info.plist metadata & align versions
SDK_VERSION="$(xcrun --sdk iphoneos --show-sdk-version)"
SDK_BUILD="$(xcrun --sdk iphoneos --show-sdk-build-version)"
SDK_NAME="iphoneos${SDK_VERSION}"
BUILD_OS="$(sw_vers -buildVersion)"
XCODE_APP_DIR="$(CDPATH= cd -- "$DEVELOPER_DIR/.." && pwd)"
DT_XCODE="$(/usr/libexec/PlistBuddy -c 'Print :DTXcode' "$XCODE_APP_DIR/Info.plist" 2>/dev/null || echo "2600")"
DT_XCODE_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :DTXcodeBuild' "$XCODE_APP_DIR/Info.plist" 2>/dev/null || echo "$SDK_BUILD")"

SHORT_VER="$VERSION_OVERRIDE"
if [ -z "$SHORT_VER" ]; then
    SHORT_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SIGNED_APP/Info.plist")"
fi
BUILD_VER="$BUILD_OVERRIDE"
if [ -z "$BUILD_VER" ]; then
    BUILD_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$SIGNED_APP/Info.plist")"
fi

python3 - "$SIGNED_APP/Info.plist" "$SIGNED_EXT/Info.plist" "$AC_PLIST" \
    "$APP_BUNDLE_ID" "$EXT_BUNDLE_ID" "$SETTINGS_GROUP" "$SHORT_VER" "$BUILD_VER" \
    "$SDK_VERSION" "$SDK_BUILD" "$SDK_NAME" "$DT_XCODE" "$DT_XCODE_BUILD" "$BUILD_OS" <<'PY'
import plistlib, sys

(
    app_plist_path, ext_plist_path, ac_plist_path,
    app_bid, ext_bid, settings_group, short_ver, build_ver,
    sdk_ver, sdk_build, sdk_name, dt_xcode, dt_xcode_build, build_os
) = sys.argv[1:15]

with open(ac_plist_path, "rb") as f:
    ac_info = plistlib.load(f)

common_dt = {
    "BuildMachineOSBuild": build_os,
    "CFBundleSupportedPlatforms": ["iPhoneOS"],
    "DTCompiler": "com.apple.compilers.llvm.clang.1_0",
    "DTPlatformBuild": sdk_build,
    "DTPlatformName": "iphoneos",
    "DTPlatformVersion": sdk_ver,
    "DTSDKBuild": sdk_build,
    "DTSDKName": sdk_name,
    "DTXcode": dt_xcode,
    "DTXcodeBuild": dt_xcode_build,
    "MinimumOSVersion": "16.0",
    "UIRequiredDeviceCapabilities": ["arm64"],
    "CFBundleShortVersionString": short_ver,
    "CFBundleVersion": build_ver,
    "JuxuSettingsGroup": settings_group,
}

with open(app_plist_path, "rb") as f:
    app_pl = plistlib.load(f)
app_pl.update(common_dt)
app_pl["CFBundleIdentifier"] = app_bid
app_pl["ITSAppUsesNonExemptEncryption"] = False
for k in ("CFBundleIcons", "CFBundleIcons~ipad"):
    if k in ac_info:
        app_pl[k] = ac_info[k]
with open(app_plist_path, "wb") as f:
    plistlib.dump(app_pl, f, fmt=plistlib.FMT_XML)

with open(ext_plist_path, "rb") as f:
    ext_pl = plistlib.load(f)
ext_pl.update(common_dt)
ext_pl["CFBundleIdentifier"] = ext_bid
with open(ext_plist_path, "wb") as f:
    plistlib.dump(ext_pl, f, fmt=plistlib.FMT_XML)
PY

# Embed App Store provisioning profiles
cp "$APP_PROFILE_PATH" "$SIGNED_APP/embedded.mobileprovision"
cp "$EXT_PROFILE_PATH" "$SIGNED_EXT/embedded.mobileprovision"

# 6. Write Distribution entitlements (get-task-allow=false, explicit keychain-access-groups)
APP_ENT="$TMP_DIR/JuxuApp.appstore.entitlements"
EXT_ENT="$TMP_DIR/JuxuKeyboard.appstore.entitlements"

write_dist_entitlements() {
    local out_path="$1"
    local bundle_id="$2"
    local beta_reports="$3"
    local beta_xml=""
    if [ "$beta_reports" = "true" ]; then
        beta_xml=$'\t<key>beta-reports-active</key>\n\t<true/>\n'
    fi
    cat > "$out_path" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>application-identifier</key>
	<string>${TEAM_ID}.${bundle_id}</string>
${beta_xml}	<key>com.apple.developer.team-identifier</key>
	<string>${TEAM_ID}</string>
	<key>get-task-allow</key>
	<false/>
	<key>keychain-access-groups</key>
	<array>
		<string>${SETTINGS_GROUP}</string>
	</array>
</dict>
</plist>
EOF
}

write_dist_entitlements "$EXT_ENT" "$EXT_BUNDLE_ID" "$EXT_BETA_REPORTS"
write_dist_entitlements "$APP_ENT" "$APP_BUNDLE_ID" "$APP_BETA_REPORTS"

# Sign extension first, then host app (with secure timestamp for App Store Distribution)
echo "==> Distribution-signing $SIGNED_EXT..."
codesign --force --sign "$SIGN_ID" \
    --entitlements "$EXT_ENT" \
    --generate-entitlement-der \
    --timestamp \
    "$SIGNED_EXT"

echo "==> Distribution-signing $SIGNED_APP..."
codesign --force --sign "$SIGN_ID" \
    --entitlements "$APP_ENT" \
    --generate-entitlement-der \
    --timestamp \
    "$SIGNED_APP"

# 7. Strict App Store pre-flight compliance verification
echo "==> Running strict App Store pre-flight compliance checks..."
codesign --verify --deep --strict "$SIGNED_APP"

python3 - "$SIGNED_APP" "$SIGNED_EXT" "$REPO_ROOT/ios-app/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png" "$TEAM_ID" "$APP_BUNDLE_ID" "$EXT_BUNDLE_ID" "$SETTINGS_GROUP" <<'PY'
import json, os, plistlib, struct, subprocess, sys

app_path, ext_path, icon1024_src, team_id, app_bid, ext_bid, settings_group = sys.argv[1:8]

assets_car = os.path.join(app_path, "Assets.car")
assert os.path.isfile(assets_car), "Missing Assets.car in host app bundle!"
with open(icon1024_src, "rb") as f:
    hdr = f.read(26)
w, h, _, ct = struct.unpack(">IIBB", hdr[16:26])
assert (w, h) == (1024, 1024) and ct == 2, (
    f"Source AppIcon1024.png must be opaque 1024x1024 RGB (color_type=2), got {w}x{h} color_type={ct}"
)
asset_info = json.loads(
    subprocess.check_output(["xcrun", "--sdk", "iphoneos", "assetutil", "--info", assets_car], stderr=subprocess.DEVNULL, text=True)
)
opaque_1024 = [
    entry for entry in asset_info
    if isinstance(entry, dict)
    and entry.get("Name") == "AppIcon"
    and entry.get("PixelWidth") == 1024
    and entry.get("PixelHeight") == 1024
    and entry.get("Opaque") is True
]
assert opaque_1024, "Assets.car missing opaque 1024x1024 AppIcon rendition!"

versions = []
for label, path, bid in [("Host App", app_path, app_bid), ("Keyboard Ext", ext_path, ext_bid)]:
    with open(os.path.join(path, "Info.plist"), "rb") as f:
        info = plistlib.load(f)
    assert info.get("CFBundleIdentifier") == bid, f"{label}: CFBundleIdentifier mismatch"
    assert info.get("JuxuSettingsGroup") == settings_group, f"{label}: JuxuSettingsGroup mismatch"
    assert info.get("MinimumOSVersion") == "16.0", f"{label}: MinimumOSVersion missing"
    assert "arm64" in (info.get("UIRequiredDeviceCapabilities") or []), f"{label}: UIRequiredDeviceCapabilities must include 'arm64'"
    assert info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], f"{label}: CFBundleSupportedPlatforms mismatch"
    versions.append((info.get("CFBundleShortVersionString"), info.get("CFBundleVersion")))
    if label == "Host App":
        assert info.get("ITSAppUsesNonExemptEncryption") is False, "Host App: ITSAppUsesNonExemptEncryption must be false"

    priv_path = os.path.join(path, "PrivacyInfo.xcprivacy")
    assert os.path.isfile(priv_path), f"{label}: missing PrivacyInfo.xcprivacy"
    with open(priv_path, "rb") as f:
        priv = plistlib.load(f)
    assert priv.get("NSPrivacyTracking") is False, f"{label}: NSPrivacyTracking must be false"
    assert priv.get("NSPrivacyCollectedDataTypes") == [], f"{label}: NSPrivacyCollectedDataTypes must be empty"
    apis = {d["NSPrivacyAccessedAPIType"]: d["NSPrivacyAccessedAPITypeReasons"] for d in priv.get("NSPrivacyAccessedAPITypes", [])}
    assert "NSPrivacyAccessedAPICategoryFileTimestamp" in apis, f"{label}: missing FileTimestamp reason"
    assert "NSPrivacyAccessedAPICategorySystemBootTime" in apis, f"{label}: missing SystemBootTime reason"
    if label == "Keyboard Ext":
        assert "NSPrivacyAccessedAPICategoryUserDefaults" in apis, f"{label}: missing UserDefaults reason"

    ent_xml = subprocess.check_output(["codesign", "-d", "--entitlements", ":-", path], stderr=subprocess.DEVNULL)
    ent = plistlib.loads(ent_xml)
    expected_aid = f"{team_id}.{bid}"
    assert ent.get("application-identifier") == expected_aid, f"{label}: application-identifier mismatch"
    assert ent.get("com.apple.developer.team-identifier") == team_id, f"{label}: team-identifier mismatch"
    assert ent.get("get-task-allow") is False, f"{label}: get-task-allow must be false for App Store Distribution"
    kag = ent.get("keychain-access-groups", [])
    assert kag == [settings_group], f"{label}: keychain-access-groups must be [{settings_group!r}], got {kag!r}"
    print(f"    OK {label}: bundle={bid}, ver={info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), privacy=OK, keychain={kag}")

assert versions[0] == versions[1], f"Version mismatch between Host App {versions[0]} and Keyboard Ext {versions[1]}"
print(f"    OK Assets.car + opaque RGB AppIcons + version parity ({versions[0][0]} build {versions[0][1]})")
PY

# 8. Package App Store .ipa
if [ -z "$OUTPUT_IPA" ]; then
    OUTPUT_IPA="$REPO_ROOT/build/Juxu-${SHORT_VER}-build${BUILD_VER}-AppStore.ipa"
fi
mkdir -p "$(dirname "$OUTPUT_IPA")"
rm -f "$OUTPUT_IPA"
(cd "$STAGE_ROOT" && zip -qry "$OUTPUT_IPA" Payload)
echo "✓ App Store Distribution IPA ready: $OUTPUT_IPA"

# 9. Optional App Store Connect validation / upload via xcrun altool
if [ "$DO_VALIDATE" = "1" ] || [ "$DO_UPLOAD" = "1" ]; then
    if [ -z "$API_KEY_ID" ]; then
        KEY_FILES=("$HOME"/.appstoreconnect/private_keys/AuthKey_*.p8)
        if [ "${#KEY_FILES[@]}" -eq 1 ] && [ -f "${KEY_FILES[0]}" ]; then
            base="$(basename "${KEY_FILES[0]}")"
            API_KEY_ID="${base#AuthKey_}"
            API_KEY_ID="${API_KEY_ID%.p8}"
        fi
    fi
    if [ -z "$API_KEY_ID" ] || [ -z "$API_ISSUER_ID" ]; then
        echo "error: --validate / --upload requires --api-key <KEY_ID> and --api-issuer <ISSUER_ID> (or ASC_API_KEY_ID / ASC_API_ISSUER_ID)." >&2
        exit 1
    fi
    if [ "$DO_VALIDATE" = "1" ]; then
        echo "==> Validating IPA with App Store Connect (xcrun altool --validate-app)..."
        xcrun altool --validate-app -f "$OUTPUT_IPA" -t ios \
            --apiKey "$API_KEY_ID" --apiIssuer "$API_ISSUER_ID"
        echo "✓ App Store Connect validation passed!"
    fi
    if [ "$DO_UPLOAD" = "1" ]; then
        echo "==> Uploading IPA to App Store Connect / TestFlight (xcrun altool --upload-app)..."
        xcrun altool --upload-app -f "$OUTPUT_IPA" -t ios \
            --apiKey "$API_KEY_ID" --apiIssuer "$API_ISSUER_ID"
        echo "✓ Upload to App Store Connect / TestFlight succeeded!"
    fi
fi
