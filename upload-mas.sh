#!/bin/zsh
# Archive QRMacBrowser for the Mac App Store and upload it to App Store Connect — v1.0.0
#
#   ./upload-mas.sh              archive, export, validate, then upload
#   ./upload-mas.sh --validate   archive, export and validate only
#
# Xcode signs automatically with the team's distribution certificates.  The upload uses an
# App Store Connect API key (Users and Access > Integrations > App Store Connect API), kept
# at ~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8 with the Issuer ID in
# ~/.appstoreconnect/issuer_id, so no password or identifier is written in this script.
# Raise CURRENT_PROJECT_VERSION in project.yml (then xcodegen generate) for every new upload.
set -e
cd "${0:A:h}"

APP_ID="6848827904"                    # QRMacBrowser: Scan to Browser in App Store Connect
BUNDLE="com.timmccoy.QRMacBrowser"
OUT="build/mas"
KEYDIR="$HOME/.appstoreconnect/private_keys"

KEYFILE=$(ls "$KEYDIR"/AuthKey_*.p8 2>/dev/null | head -1)
[[ -n "$KEYFILE" ]] || { echo "error: no AuthKey_*.p8 in $KEYDIR" >&2; exit 1; }
KEYID="${${KEYFILE:t}#AuthKey_}"; KEYID="${KEYID%.p8}"
ISSUER=$(cat "$HOME/.appstoreconnect/issuer_id" 2>/dev/null || true)
[[ -n "$ISSUER" ]] || { echo "error: no issuer id in ~/.appstoreconnect/issuer_id" >&2; exit 1; }

echo "==> archiving"
xcodegen generate >/dev/null
rm -rf "$OUT/QRMacBrowser.xcarchive" "$OUT/export"
mkdir -p "$OUT"
cat > "$OUT/ExportOptions.plist" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>teamID</key><string>RUDN8D7ZN9</string>
	<key>signingStyle</key><string>automatic</string>
	<key>destination</key><string>export</string>
</dict>
</plist>
X
xcodebuild -project QRMacBrowser.xcodeproj -scheme QRMacBrowser -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$OUT/QRMacBrowser.xcarchive" \
    -allowProvisioningUpdates archive 2>&1 | tail -1
echo "==> exporting"
xcodebuild -exportArchive -archivePath "$OUT/QRMacBrowser.xcarchive" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/export" \
    -allowProvisioningUpdates 2>&1 | tail -1

PKG="$OUT/export/QRMacBrowser.pkg"
PLIST="$OUT/QRMacBrowser.xcarchive/Products/Applications/QRMacBrowser.app/Contents/Info.plist"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$PLIST")
BUILD=$(plutil -extract CFBundleVersion raw "$PLIST")
COMMON=(-f "$PKG" -t macos --apple-id "$APP_ID" --bundle-id "$BUNDLE"
        --bundle-version "$BUILD" --bundle-short-version-string "$VERSION"
        --apiKey "$KEYID" --apiIssuer "$ISSUER")

echo "==> validating $PKG (version $VERSION, build $BUILD)"
xcrun altool --validate-app "${COMMON[@]}"
if [[ "$1" == "--validate" ]]; then echo "validated, not uploaded"; exit 0; fi
echo "==> uploading"
xcrun altool --upload-app "${COMMON[@]}"
echo "uploaded; it appears in App Store Connect after processing"
