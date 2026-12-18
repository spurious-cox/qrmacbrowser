#!/bin/zsh
set -e
# Usage: ./build.sh [--install]   (signed with the Developer ID by default; SIGN_ID=- gives an ad-hoc build)
cd "${0:A:h}"
APP=build/QRMacBrowser.app
SIGN_ID="${SIGN_ID:-4208ABA3EC12F24C1F09C7BB624EFF68B44259DB}"
rm -rf build && mkdir -p $APP/Contents/MacOS
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 App/main.swift -o $APP/Contents/MacOS/QRMacBrowser
cp Info.plist $APP/Contents/Info.plist
# App icon: the PNG sizes in the asset catalog become AppIcon.icns for this swiftc build.
ICONSET=build/AppIcon.iconset
mkdir -p $ICONSET $APP/Contents/Resources
A=App/Assets.xcassets/AppIcon.appiconset
cp $A/icon_16.png   $ICONSET/icon_16x16.png
cp $A/icon_32.png   $ICONSET/icon_16x16@2x.png
cp $A/icon_32.png   $ICONSET/icon_32x32.png
cp $A/icon_64.png   $ICONSET/icon_32x32@2x.png
cp $A/icon_128.png  $ICONSET/icon_128x128.png
cp $A/icon_256.png  $ICONSET/icon_128x128@2x.png
cp $A/icon_256.png  $ICONSET/icon_256x256.png
cp $A/icon_512.png  $ICONSET/icon_256x256@2x.png
cp $A/icon_512.png  $ICONSET/icon_512x512.png
cp $A/icon_1024.png $ICONSET/icon_512x512@2x.png
iconutil -c icns $ICONSET -o $APP/Contents/Resources/AppIcon.icns
codesign --force --options runtime --entitlements App/QRMacBrowser.entitlements \
  --sign "$SIGN_ID" $APP
codesign --verify --strict $APP && echo "built $APP"
if [[ "$1" == "--install" ]]; then
  pkill -x QRMacBrowser || true
  rm -rf /Applications/QRMacBrowser.app
  cp -R $APP /Applications/QRMacBrowser.app
  echo "installed /Applications/QRMacBrowser.app"
fi
