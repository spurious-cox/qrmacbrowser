# QRMacBrowser 1.1.1

Read a QR code with your Mac's camera, or from anywhere on your screen, and open its web link in your default browser.

This was QRSafari, but why limit it to Safari? Links now open in whichever browser macOS has set as the default (Safari, Chrome, Firefox, Arc and so on).

QRMacBrowser lives in the menu bar. Click its icon and choose **Scan QR Code**,
or press the hotkey:

    ⌃⌥B        scan a QR code

A small camera window opens. The preview is mirrored, like a mirror, so the card is easy to line up, and everything outside the dashed square is blurred. When it reads a QR code containing a web
address (http or https), your default browser opens that page, the address is copied to the clipboard, and the window closes. If
the code holds anything else, such as plain text, the text is shown in the
window and nothing is opened. Press Esc to close the window.

Choose **Read From > Screen** in the menu to read a QR code that is already showing on your screen, such as in a browser or a PDF. The scan is instant: there is no window, and the first web link found on any display opens in your default browser. If no code is showing, the alert offers **Wait**: QRMacBrowser keeps scanning every display, once a second for up to two minutes, so you can bring up the code on another screen. The menu-bar icon becomes an hourglass while it waits, and **Stop Waiting for QR Code** cancels. **Read From > Camera** returns to the camera. The choice is remembered between launches.

The first time you scan, macOS asks for permission to use the camera, or for Screen Recording when reading the screen.

## Requirements

macOS 14 or later, Apple silicon (arm64), and the Xcode command-line tools to
build.

## Build

    ./build.sh              build QRMacBrowser.app into build/
    ./build.sh --install    build and copy it to /Applications

The app is signed with a Developer ID by default. Set `SIGN_ID=-` for an ad-hoc build.

## Privacy

QRMacBrowser collects nothing. See PRIVACY.md.

## Issues

Problems or suggestions: https://github.com/spurious-cox/qrmacbrowser/issues

## License

MIT. See LICENSE.
