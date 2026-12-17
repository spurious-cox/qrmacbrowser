#!/usr/bin/python3
"""Lay QRMacBrowser's window captures on 2880x1800 red backgrounds with a headline,
for the Mac App Store - v1.0.0

    AppStore/raw/scan.png   the scan window with a QR code in the square (window capture)
    AppStore/raw/text.png   the window after scanning a code that holds plain text

    /usr/bin/python3 AppStore/compose_shots.py     writes AppStore/screenshots/qrmacbrowser-N.png

Capture a window with Shift-Command-4, then Space, then click the window: macOS saves a
PNG of just that window.  A shot is skipped when its capture is missing.
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw")
OUT = os.path.join(HERE, "screenshots")
os.makedirs(OUT, exist_ok=True)
W, H = 2880, 1800
FONT = "/System/Library/Fonts/HelveticaNeue.ttc"
TOP, BOTTOM = (238, 62, 84), (150, 22, 38)      # the red of the app icon, darker at the bottom


def font(size, bold=False):
    return ImageFont.truetype(FONT, size, index=1 if bold else 0)


def background():
    img = Image.new("RGB", (W, H))
    px = img.load()
    for y in range(H):
        t = y / (H - 1)
        for x in range(W):
            d = (x / W) * 0.25                  # a little diagonal, like the blue ones
            u = min(1.0, t * 0.85 + d)
            px[x, y] = tuple(int(TOP[i] + (BOTTOM[i] - TOP[i]) * u) for i in range(3))
    return img


def place(canvas, window, top):
    box_w, box_h = 1440, H - top - 150
    scale = min(box_w / window.width, box_h / window.height)
    size = (int(window.width * scale), int(window.height * scale))
    window = window.resize(size, Image.LANCZOS).convert("RGBA")
    x = (W - size[0]) // 2
    shadow = Image.new("RGBA", (size[0] + 240, size[1] + 240), (0, 0, 0, 0))
    mask = window.getchannel("A").point(lambda v: 150 if v > 0 else 0)
    shadow.paste((0, 0, 0, 255), (120, 150), mask)
    shadow.putalpha(shadow.getchannel("A").filter(ImageFilter.GaussianBlur(40)))
    canvas.paste(shadow, (x - 120, top - 120), shadow)
    canvas.paste(window, (x, top), window)


SHOTS = [
    ("scan.png", "Hold a QR code up to your Mac's camera",
     "Frame it in the square. QRMacBrowser opens the link in your default browser."),
    ("scan.png", "Opens links in the browser you already use",
     "Safari, Chrome, Firefox, Arc or any other. Change your default and it follows."),
    ("text.png", "Anything else is shown, never launched",
     "Only http and https links open. Other codes appear in the window."),
]

n = 0
for name, title, sub in SHOTS:
    path = os.path.join(RAW, name)
    if not os.path.exists(path):
        print("skipped (no %s): %s" % (name, title))
        continue
    n += 1
    canvas = background().convert("RGBA")
    d = ImageDraw.Draw(canvas)
    d.text((W / 2, 230), title, font=font(116, True), fill=(255, 255, 255), anchor="mm")
    d.text((W / 2, 370), sub, font=font(54), fill=(255, 226, 230), anchor="mm")
    place(canvas, Image.open(path).convert("RGBA"), 470)
    out = os.path.join(OUT, "qrmacbrowser-%d.png" % n)
    canvas.convert("RGB").save(out)
    print("wrote", out)
