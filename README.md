# QRMacBrowser 1.0.0

Hold a QR code up to your Mac's camera and open its web link in your default browser.

This was QRSafari, but why limit it to Safari? Links now open in whichever browser macOS has set as the default (Safari, Chrome, Firefox, Arc and so on).

QRMacBrowser lives in the menu bar. Click its icon and choose **Scan QR Code**,
or press the hotkey:

    ⌃⌥B        scan a QR code

A small camera window opens. The preview is mirrored, like a mirror, so the card is easy to line up, and everything outside the dashed square is blurred. When it reads a QR code containing a web
address (http or https), your default browser opens that page and the window closes. If
the code holds anything else, such as plain text, the text is shown in the
window and nothing is opened. Press Esc to close the window.

The first time you scan, macOS asks for permission to use the camera.

## Requirements

macOS 13 or later, Apple silicon (arm64), and the Xcode command-line tools to
build.

## Build

    ./build.sh              build QRMacBrowser.app into build/
    ./build.sh --install    build and copy it to /Applications

The app is signed ad hoc. To use a signing identity, set `SIGN_ID` first.

## Privacy

QRMacBrowser collects nothing. See PRIVACY.md.

## Issues

Problems or suggestions: https://github.com/spurious-cox/qrmacbrowser/issues

## License

MIT. See LICENSE.
