#!/bin/bash

set -euo pipefail

cd "$(dirname "$0")"

PROJECT_NAME=Erosion
BRAND_NAME=ErosionX
APP_VERSION=$(grep -m1 'MARKETING_VERSION =' "$PROJECT_NAME.xcodeproj/project.pbxproj" | sed -E 's/.*= *([^;]+);/\1/' | tr -d '[:space:]')
IPA_NAME="${BRAND_NAME}_v${APP_VERSION}_Bilingual.ipa"

echo "[*] $BRAND_NAME v$APP_VERSION Build Script"

rm -rf build
rm -f "${BRAND_NAME}"_*.ipa Erosion_*.ipa

WORKING_LOCATION="$(pwd)"
mkdir -p build
cd build

echo "[*] Building..."
if [[ $* == *--debug* ]]; then
    xcodebuild -project "$WORKING_LOCATION/$PROJECT_NAME.xcodeproj" \
        -scheme "$PROJECT_NAME" \
        -configuration Debug \
        -derivedDataPath "$WORKING_LOCATION/build/DerivedDataApp" \
        -destination 'generic/platform=iOS' \
        clean build \
        CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS="" CODE_SIGNING_ALLOWED="NO"

    DD_APP_PATH="$WORKING_LOCATION/build/DerivedDataApp/Build/Products/Debug-iphoneos/$PROJECT_NAME.app"
else
    xcodebuild -project "$WORKING_LOCATION/$PROJECT_NAME.xcodeproj" \
        -scheme "$PROJECT_NAME" \
        -configuration Release \
        -derivedDataPath "$WORKING_LOCATION/build/DerivedDataApp" \
        -destination 'generic/platform=iOS' \
        build \
        CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS="" CODE_SIGNING_ALLOWED="NO" \
        ASSETCATALOG_COMPILER_OPTIMIZATION=space DEPLOYMENT_POSTPROCESSING=YES STRIP_SWIFT_SYMBOLS=YES SEPARATE_STRIP=YES STRIP_STYLE=all

    DD_APP_PATH="$WORKING_LOCATION/build/DerivedDataApp/Build/Products/Release-iphoneos/$PROJECT_NAME.app"
fi

TARGET_APP="$WORKING_LOCATION/build/$PROJECT_NAME.app"
cp -R "$DD_APP_PATH" "$TARGET_APP"

echo "[*] Stripping temporary signatures..."
codesign --remove "$TARGET_APP" 2>/dev/null || true
rm -rf "$TARGET_APP/_CodeSignature" "$TARGET_APP/embedded.mobileprovision"
if [ -d "$TARGET_APP/PlugIns" ]; then
    while IFS= read -r -d '' appex; do
        codesign --remove "$appex" 2>/dev/null || true
        rm -rf "$appex/_CodeSignature" "$appex/embedded.mobileprovision"
    done < <(find "$TARGET_APP/PlugIns" -maxdepth 1 -name '*.appex' -print0)
fi

echo "[*] Ad-hoc signing nested binaries, Widget extension & embedding App Group entitlements..."
while IFS= read -r -d '' item; do
    codesign --force --sign - --timestamp=none "$item"
done < <(find "$TARGET_APP" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0)

if [ -d "$TARGET_APP/PlugIns" ]; then
    while IFS= read -r -d '' appex; do
        codesign --force --sign - \
            --entitlements "$WORKING_LOCATION/ErosionBridgeWidget/ErosionBridgeWidget.entitlements" \
            --generate-entitlement-der \
            --timestamp=none \
            "$appex"
    done < <(find "$TARGET_APP/PlugIns" -maxdepth 1 -name '*.appex' -print0)
fi

codesign --force --sign - \
    --entitlements "$WORKING_LOCATION/Erosion/Erosion.entitlements" \
    --generate-entitlement-der \
    --timestamp=none \
    "$TARGET_APP"

echo "[*] Verifying bundle identity, embedded entitlements & VideoCAML template..."
python3 - "$TARGET_APP" <<'VERIFY_BUNDLE'
import os, plistlib, subprocess, sys

app = sys.argv[1]
subprocess.run(["codesign", "--verify", "--strict", app], check=True)

with open(os.path.join(app, "Info.plist"), "rb") as f:
    info = plistlib.load(f)
bid = info.get("CFBundleIdentifier")
display = info.get("CFBundleDisplayName")
assert bid == "com.altion.ErosionX", f"Unexpected CFBundleIdentifier: {bid}"
assert display == "ErosionX", f"Unexpected CFBundleDisplayName: {display}"

ent_raw = subprocess.run(
    ["codesign", "-d", "--entitlements", "-", "--xml", app],
    capture_output=True,
    check=True,
).stdout
ent = plistlib.loads(ent_raw)
groups = ent.get("com.apple.security.application-groups", [])
assert "group.com.altion.ErosionX" in groups, f"Missing expected App Group: {groups}"
assert not ent.get("com.apple.developer.team-identifier"), "Ad-hoc IPA must not embed a developer Team ID"

meta = subprocess.run(["codesign", "-dvv", app], capture_output=True, text=True, check=True).stderr
assert "Signature=adhoc" in meta and "TeamIdentifier=not set" in meta, f"Unexpected signature metadata: {meta}"

caml_dir = os.path.join(app, "VideoCAML.bundle", "versions", "1", "contents")
assert os.path.isdir(caml_dir), f"Missing VideoCAML.bundle directory structure at {caml_dir}"
facet_zh = os.path.join(app, "FacetStrings.bundle", "zh-Hans.lproj", "Localizable.strings")
assert os.path.isfile(facet_zh), f"Missing FacetStrings.bundle zh-Hans strings at {facet_zh}"
silent_m4a = os.path.join(app, "AirBeepStartSilence.m4a")
assert os.path.isfile(silent_m4a), f"Missing AirBeepStartSilence.m4a at {silent_m4a}"

widget_appex = os.path.join(app, "PlugIns", "ErosionBridgeWidget.appex")
assert os.path.isdir(widget_appex), f"Missing ErosionBridgeWidget.appex at {widget_appex}"
subprocess.run(["codesign", "--verify", "--strict", widget_appex], check=True)
with open(os.path.join(widget_appex, "Info.plist"), "rb") as wf:
    winfo = plistlib.load(wf)
assert winfo.get("CFBundleIdentifier") == "com.altion.ErosionX.BridgeWidget", f"Unexpected widget bundle ID: {winfo.get('CFBundleIdentifier')}"
assert winfo.get("CFBundleShortVersionString") == info.get("CFBundleShortVersionString"), "Widget MARKETING_VERSION mismatch"
assert winfo.get("CFBundleVersion") == info.get("CFBundleVersion"), "Widget CURRENT_PROJECT_VERSION mismatch"
went = plistlib.loads(subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", widget_appex], capture_output=True, check=True).stdout)
assert "group.com.altion.ErosionX" in went.get("com.apple.security.application-groups", []), "Widget missing App Group entitlement"
assert not went.get("com.apple.developer.team-identifier"), "Widget must not embed a developer Team ID"

print(f"[OK] Verified {display} ({bid}) + ErosionBridgeWidget.appex v{info.get('CFBundleShortVersionString')} (Build {info.get('CFBundleVersion')}), AppGroups={groups}")
VERIFY_BUNDLE

echo "[*] Packaging IPA..."
mkdir Payload
cp -R "$TARGET_APP" "Payload/$PROJECT_NAME.app"
zip -9qry "$BRAND_NAME.ipa" Payload
rm -rf Payload

cd "$WORKING_LOCATION"
if [[ $* == *--debug* ]]; then
    OUT_IPA="${BRAND_NAME}_v${APP_VERSION}_Bilingual.debug.ipa"
else
    OUT_IPA="$IPA_NAME"
fi
mv "$WORKING_LOCATION/build/$BRAND_NAME.ipa" "./$OUT_IPA"
rm -rf "$WORKING_LOCATION/build/"
echo "[*] Output IPA: $(pwd)/$OUT_IPA"
