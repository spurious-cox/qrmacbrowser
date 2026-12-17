#!/bin/zsh
# Notarize QRMacBrowser.app and wrap it in a distributable disk image — v1.0.0
#
#   ./release.sh    builds, signs with a Developer ID, notarizes and staples the app,
#                   then makes, signs, notarizes and staples build/QRMacBrowser-<version>.dmg
#
# Notarization uses a notarytool keychain profile, so no password lives here.  The
# identity is selected by SHA-1 hash, never by name, and signing uses --timestamp
# and the hardened runtime, which notarization requires.  Nothing is installed.
set -e
cd "${0:A:h}"

SIGN_ID="4208ABA3EC12F24C1F09C7BB624EFF68B44259DB"
PROFILE="PixProNotary"
APP="build/QRMacBrowser.app"

security find-identity -p codesigning | grep -q "$SIGN_ID" \
    || { echo "error: signing identity not in the keychain" >&2; exit 1; }
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
    || { echo "error: no notary profile '$PROFILE' in the keychain" >&2; exit 1; }

echo "==> building"
./build.sh
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
DMG="build/QRMacBrowser-${VERSION}.dmg"

echo "==> signing with the Developer ID"
codesign --force --timestamp --options runtime \
    --entitlements App/QRMacBrowser.entitlements --sign "$SIGN_ID" "$APP"
codesign --verify --deep --strict "$APP"

echo "==> notarizing the app (QRMacBrowser $VERSION)"
rm -f build/QRMacBrowser_notarize.zip
ditto -c -k --keepParent "$APP" build/QRMacBrowser_notarize.zip
xcrun notarytool submit build/QRMacBrowser_notarize.zip --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"

echo "==> building the disk image"
rm -rf build/dmg "$DMG"
mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Applications
# hdiutil sometimes answers "Resource busy" on a folder written seconds earlier; it
# clears on its own, so retry rather than abandon an app that is already notarized.
for attempt in 1 2 3 4 5; do
    if hdiutil create -volname "QRMacBrowser" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null 2>build/hdiutil.err; then
        break
    fi
    echo "    hdiutil attempt $attempt failed: $(tr -d '\n' < build/hdiutil.err)"
    [[ $attempt == 5 ]] && { echo "error: could not build the disk image" >&2; exit 1; }
    sleep 5
done
rm -rf build/dmg build/hdiutil.err

echo "==> signing and notarizing the disk image"
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"

echo "==> results"
echo "    dmg:      $DMG  ($(du -h "$DMG" | cut -f1))"
echo "    sha256:   $(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "    stapled:  app $(xcrun stapler validate "$APP" >/dev/null 2>&1 && echo YES || echo no), dmg $(xcrun stapler validate "$DMG" >/dev/null 2>&1 && echo YES || echo no)"
spctl -a -t open --context context:primary-signature -v "$DMG" 2>&1 | sed 's/^/    gatekeeper: /'
