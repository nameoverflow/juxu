#!/usr/bin/env bash
# 句序 (Juxu) iOS 真机一键正式签名与安装脚本
#
# 默认使用付费团队 (LBDWT733YM) 的 1 年期 Provisioning Profile 与正式包名:
#   - Host App:           im.juxu.app
#   - Keyboard Extension: im.juxu.app.keyboard
#   - Keychain Group:     LBDWT733YM.im.juxu.settings (显式写入，禁止通配符以防 -34018)
#
# 用法:
#   bash scripts/install_ios.sh
#   bash scripts/install_ios.sh --device 00008150-001A74C23A52401C
#   bash scripts/install_ios.sh --skip-build --no-install
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"

TEAM_ID="${JUXU_TEAM_ID:-LBDWT733YM}"
APP_BUNDLE_ID="${JUXU_APP_BUNDLE_ID:-im.juxu.app}"
EXT_BUNDLE_ID="${JUXU_EXT_BUNDLE_ID:-im.juxu.app.keyboard}"
SETTINGS_GROUP="${JUXU_SETTINGS_GROUP:-}"
DEVICE_ID="${JUXU_IOS_DEVICE:-}"
SIGN_ID="${JUXU_IOS_SIGN_IDENTITY:-}"
SKIP_BUILD=0
NO_INSTALL=0
ALLOW_SHORT_PROFILE=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --device)
            DEVICE_ID="${2:?--device requires a device UDID}"
            shift 2
            ;;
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
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --no-install)
            NO_INSTALL=1
            shift
            ;;
        --allow-short-profile)
            ALLOW_SHORT_PROFILE=1
            shift
            ;;
        -h|--help)
            sed -n '2,15p' "$0"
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

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/juxu-ios-sign.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Resolve target physical iOS device if needed
if [ -z "$DEVICE_ID" ] && [ "$NO_INSTALL" = "0" ]; then
    DEV_JSON="$TMP_DIR/devices.json"
    xcrun devicectl list devices --json-output "$DEV_JSON" >/dev/null
    DEVICE_ID="$(python3 - "$DEV_JSON" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    data = json.load(f)
devices = data.get("result", {}).get("devices", [])
candidates = []
for d in devices:
    hw = d.get("hardwareProperties", {})
    cp = d.get("connectionProperties", {})
    dp = d.get("deviceProperties", {})
    if hw.get("reality") != "physical":
        continue
    if hw.get("platform") not in ("iOS", "iPadOS", None):
        continue
    udid = hw.get("udid") or d.get("identifier")
    if not udid:
        continue
    pairing = cp.get("pairingState", "")
    tunnel = cp.get("tunnelState", "")
    score = (1 if pairing == "paired" else 0, 1 if tunnel in ("connected", "available") else 0)
    candidates.append((score, udid, dp.get("name", "")))
candidates.sort(reverse=True)
if candidates:
    print(candidates[0][1])
PY
)"
    if [ -z "$DEVICE_ID" ]; then
        echo "error: no paired physical iOS device found via devicectl. Connect/pair iPhone or pass --device <UDID>." >&2
        exit 1
    fi
fi

# 2. Resolve Apple Development signing identity matching TEAM_ID
if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(python3 - "$TEAM_ID" <<'PY'
import re, subprocess, sys
team_id = sys.argv[1]
valid_out = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"], text=True)
identities = re.findall(r'\b([0-9A-F]{40})\b\s+"([^"]+)"', valid_out)
dev_hashes = [h for h, name in identities if name.startswith("Apple Development:")]
if not dev_hashes:
    sys.exit(1)

pem_all = subprocess.check_output(["security", "find-certificate", "-a", "-Z", "-p"], text=True)
chunks = re.split(r'(?=SHA-256 hash:)', pem_all)
cert_by_sha1 = {}
for c in chunks:
    m1 = re.search(r'SHA-1 hash:\s*([0-9A-F]{40})', c)
    mp = re.search(r'(-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----)', c, re.S)
    if m1 and mp:
        cert_by_sha1[m1.group(1)] = mp.group(1)

for h in dev_hashes:
    pem = cert_by_sha1.get(h)
    if not pem:
        continue
    subj = subprocess.check_output(["openssl", "x509", "-noout", "-subject"], input=pem, text=True)
    if f"OU={team_id}" in subj or f"OU = {team_id}" in subj:
        print(h)
        sys.exit(0)
# Fallback to first valid Apple Development identity if OU was not matched
print(dev_hashes[0])
PY
)" || {
        echo "error: no valid 'Apple Development' signing identity found in keychain." >&2
        exit 1
    }
fi

SIGN_LABEL="$(security find-identity -v -p codesigning | grep -F "$SIGN_ID" | head -n 1 | sed 's/^[[:space:]]*//')"
echo "==> Signing Identity: ${SIGN_LABEL:-$SIGN_ID}"
if [ -n "$DEVICE_ID" ]; then
    echo "==> Target Device:    $DEVICE_ID"
fi

# 3. Locate and validate paid 1-year Provisioning Profiles for app & keyboard extension
PROF_META="$TMP_DIR/profiles.json"
python3 - "$TEAM_ID" "$SIGN_ID" "$DEVICE_ID" "$APP_BUNDLE_ID" "$EXT_BUNDLE_ID" "$ALLOW_SHORT_PROFILE" "$PROF_META" <<'PY'
import datetime, fnmatch, glob, hashlib, json, os, plistlib, subprocess, sys

team_id, sign_sha1, device_id, app_bid, ext_bid, allow_short_str, out_json = sys.argv[1:8]
allow_short = (allow_short_str == "1")
sign_sha1 = sign_sha1.upper()
now = datetime.datetime.now(datetime.timezone.utc)

search_dirs = [
    os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
    os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"),
]

profiles = []
for d in search_dirs:
    if not os.path.isdir(d):
        continue
    for path in sorted(glob.glob(os.path.join(d, "*.mobileprovision"))):
        try:
            raw = subprocess.check_output(["security", "cms", "-D", "-i", path], stderr=subprocess.DEVNULL)
            pl = plistlib.loads(raw)
        except Exception:
            continue
        teams = pl.get("TeamIdentifier", [])
        if team_id not in teams:
            continue
        exp = pl.get("ExpirationDate")
        cre = pl.get("CreationDate")
        if not exp or not cre:
            continue
        if exp.tzinfo is None:
            exp = exp.replace(tzinfo=datetime.timezone.utc)
        if cre.tzinfo is None:
            cre = cre.replace(tzinfo=datetime.timezone.utc)
        if exp <= now:
            continue
        local_prov = bool(pl.get("LocalProvision", False))
        lifetime_days = (exp - cre).days
        if not allow_short and (local_prov or lifetime_days < 30):
            continue
        cert_sha1s = {hashlib.sha1(c).hexdigest().upper() for c in pl.get("DeveloperCertificates", [])}
        if len(sign_sha1) == 40 and sign_sha1 not in cert_sha1s:
            continue
        if device_id:
            if not pl.get("ProvisionsAllDevices", False):
                if device_id not in pl.get("ProvisionedDevices", []):
                    continue
        ent = pl.get("Entitlements", {})
        app_id_pat = ent.get("application-identifier", "")
        profiles.append({
            "path": path,
            "uuid": pl.get("UUID", ""),
            "name": pl.get("Name", ""),
            "app_id": app_id_pat,
            "created": cre.isoformat(),
            "expires": exp.isoformat(),
            "lifetime_days": lifetime_days,
            "local_provision": local_prov,
            "get_task_allow": bool(ent.get("get-task-allow", True)),
            "exp_ts": exp.timestamp(),
        })

def match_profile(bundle_id):
    full_id = f"{team_id}.{bundle_id}"
    matches = []
    for p in profiles:
        pat = p["app_id"]
        if pat == full_id:
            prio = 2
        elif fnmatch.fnmatchcase(full_id, pat):
            prio = 1
        else:
            continue
        matches.append((prio, p["exp_ts"], p))
    if not matches:
        return None
    matches.sort(key=lambda x: (x[0], x[1]), reverse=True)
    return matches[0][2]

app_prof = match_profile(app_bid)
ext_prof = match_profile(ext_bid)

missing = []
if not app_prof:
    missing.append(f"{team_id}.{app_bid}")
if not ext_prof:
    missing.append(f"{team_id}.{ext_bid}")

if missing:
    print(
        "error: no valid paid (>30d, non-LocalProvision) provisioning profile found for: "
        + ", ".join(missing),
        file=sys.stderr,
    )
    print("hint: run Xcode / xcodebuild -allowProvisioningUpdates with team " + team_id, file=sys.stderr)
    sys.exit(1)

with open(out_json, "w", encoding="utf-8") as f:
    json.dump({"app": app_prof, "ext": ext_prof}, f, indent=2)

for role, bid, p in [("Host App", app_bid, app_prof), ("Keyboard Ext", ext_bid, ext_prof)]:
    print(
        f"==> Profile [{role} ({bid})]: {p['name']} "
        f"(UUID={p['uuid']}, AppID={p['app_id']}, Expires={p['expires']}, "
        f"Lifetime={p['lifetime_days']}d, Local={p['local_provision']})"
    )
PY

APP_PROFILE_PATH="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["app"]["path"])' "$PROF_META")"
EXT_PROFILE_PATH="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ext"]["path"])' "$PROF_META")"
APP_GET_TASK_ALLOW="$(python3 -c 'import json,sys; print("true" if json.load(open(sys.argv[1]))["app"]["get_task_allow"] else "false")' "$PROF_META")"
EXT_GET_TASK_ALLOW="$(python3 -c 'import json,sys; print("true" if json.load(open(sys.argv[1]))["ext"]["get_task_allow"] else "false")' "$PROF_META")"

# 4. Build iOS device bundles unless --skip-build
if [ "$SKIP_BUILD" = "0" ]; then
    echo "==> Building iOS device bundles (make ios-app)..."
    make -C "$REPO_ROOT" ios-app
fi

SRC_APP="$REPO_ROOT/ios-app/build/Juxu-device.app"
if [ ! -d "$SRC_APP" ] || [ ! -d "$SRC_APP/PlugIns/JuxuKeyboard.appex" ]; then
    echo "error: built iOS bundle not found at $SRC_APP (or missing PlugIns/JuxuKeyboard.appex)" >&2
    exit 1
fi

# 5. Stage bundle, inject formal Bundle IDs, Profiles, and explicit Keychain Access Group
STAGE_ROOT="$REPO_ROOT/build/ios-signed"
SIGNED_APP="$STAGE_ROOT/Juxu.app"
SIGNED_EXT="$SIGNED_APP/PlugIns/JuxuKeyboard.appex"
mkdir -p "$STAGE_ROOT"
rm -rf "$SIGNED_APP"
cp -R "$SRC_APP" "$SIGNED_APP"

plutil -replace CFBundleIdentifier -string "$APP_BUNDLE_ID" "$SIGNED_APP/Info.plist"
plutil -replace JuxuSettingsGroup -string "$SETTINGS_GROUP" "$SIGNED_APP/Info.plist"
plutil -replace CFBundleIdentifier -string "$EXT_BUNDLE_ID" "$SIGNED_EXT/Info.plist"
plutil -replace JuxuSettingsGroup -string "$SETTINGS_GROUP" "$SIGNED_EXT/Info.plist"

cp "$APP_PROFILE_PATH" "$SIGNED_APP/embedded.mobileprovision"
cp "$EXT_PROFILE_PATH" "$SIGNED_EXT/embedded.mobileprovision"

APP_ENT="$TMP_DIR/JuxuApp.entitlements"
EXT_ENT="$TMP_DIR/JuxuKeyboard.entitlements"

write_entitlements() {
    local out_path="$1"
    local bundle_id="$2"
    local get_task_allow="$3"
    local gta_xml="<false/>"
    if [ "$get_task_allow" = "true" ]; then
        gta_xml="<true/>"
    fi
    cat > "$out_path" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>application-identifier</key>
	<string>${TEAM_ID}.${bundle_id}</string>
	<key>com.apple.developer.team-identifier</key>
	<string>${TEAM_ID}</string>
	<key>get-task-allow</key>
	${gta_xml}
	<key>keychain-access-groups</key>
	<array>
		<string>${SETTINGS_GROUP}</string>
	</array>
</dict>
</plist>
EOF
}

write_entitlements "$EXT_ENT" "$EXT_BUNDLE_ID" "$EXT_GET_TASK_ALLOW"
write_entitlements "$APP_ENT" "$APP_BUNDLE_ID" "$APP_GET_TASK_ALLOW"

# Sign extension first, then host app
echo "==> Signing $SIGNED_EXT..."
codesign --force --sign "$SIGN_ID" \
    --entitlements "$EXT_ENT" \
    --generate-entitlement-der \
    --timestamp=none \
    "$SIGNED_EXT"

echo "==> Signing $SIGNED_APP..."
codesign --force --sign "$SIGN_ID" \
    --entitlements "$APP_ENT" \
    --generate-entitlement-der \
    --timestamp=none \
    "$SIGNED_APP"

# 6. Strict post-sign verification (guard against -34018 wildcard regression)
echo "==> Verifying code signatures & explicit Keychain entitlements..."
codesign --verify --deep --strict "$SIGNED_APP"

python3 - "$SIGNED_APP" "$SIGNED_EXT" "$TEAM_ID" "$APP_BUNDLE_ID" "$EXT_BUNDLE_ID" "$SETTINGS_GROUP" <<'PY'
import plistlib, subprocess, sys

app_path, ext_path, team_id, app_bid, ext_bid, settings_group = sys.argv[1:7]

for label, path, bid in [("Host App", app_path, app_bid), ("Keyboard Ext", ext_path, ext_bid)]:
    with open(f"{path}/Info.plist", "rb") as f:
        info = plistlib.load(f)
    assert info.get("CFBundleIdentifier") == bid, f"{label}: CFBundleIdentifier mismatch: {info.get('CFBundleIdentifier')}"
    assert info.get("JuxuSettingsGroup") == settings_group, f"{label}: JuxuSettingsGroup mismatch: {info.get('JuxuSettingsGroup')}"

    ent_xml = subprocess.check_output(["codesign", "-d", "--entitlements", ":-", path], stderr=subprocess.DEVNULL)
    ent = plistlib.loads(ent_xml)
    expected_aid = f"{team_id}.{bid}"
    assert ent.get("application-identifier") == expected_aid, f"{label}: application-identifier mismatch: {ent.get('application-identifier')}"
    assert ent.get("com.apple.developer.team-identifier") == team_id, f"{label}: team-identifier mismatch"
    kag = ent.get("keychain-access-groups", [])
    assert kag == [settings_group], f"{label}: keychain-access-groups must be [{settings_group!r}], got {kag!r}"
    assert not any("*" in g for g in kag), f"{label}: wildcard keychain-access-groups forbidden!"
    print(f"    OK {label}: bundle={bid}, app-id={expected_aid}, keychain-access-groups={kag}")
PY

if [ "$NO_INSTALL" = "1" ]; then
    echo "==> --no-install specified; signed bundle ready at $SIGNED_APP"
    exit 0
fi

# 7. Install to physical iPhone (retry once if devicectl is transiently busy)
echo "==> Installing $SIGNED_APP to device $DEVICE_ID..."
for attempt in 1 2; do
    if xcrun devicectl device install app --device "$DEVICE_ID" "$SIGNED_APP"; then
        echo "✓ 句序 (Juxu) iOS (${APP_BUNDLE_ID} + ${EXT_BUNDLE_ID}) 已正式签名并安装至设备 ${DEVICE_ID}！"
        exit 0
    fi
    if [ "$attempt" -eq 1 ]; then
        echo "warning: devicectl install busy/failed on attempt 1, retrying in 3s..." >&2
        sleep 3
    fi
done

echo "error: failed to install $SIGNED_APP onto device $DEVICE_ID after 2 attempts." >&2
exit 1
