#!/usr/bin/env python3
"""Frame raw emulator screenshots into Play Store phone screenshots.

Usage: make_store_screenshots.py RAW_DIR OUT_DIR
Expects RAW_DIR to hold the files named in SHOTS.
"""
import sys, os
from PIL import Image, ImageDraw, ImageFont

TEAL = (0, 105, 92)
W, H = 1350, 2400
SHOTS = [
    ("05_all.png", "See every table at a glance", "Free, running and billed tables, by floor"),
    ("06_order.png", "Add items in a few taps", "Search the menu, in English and Malayalam"),
    ("08_cart_unsent.png", "Send to the kitchen instantly", "One tap sends the KOT to the kitchen printer"),
    ("07_cart.png", "Track every order", "Items in the kitchen, running total, print the bill"),
    ("09_dark_tables.png", "Easy on the eyes", "Light and dark themes for long shifts"),
    ("04_pin.png", "Quick and secure sign-in", "Each waiter signs in with a personal PIN"),
    ("01_pair.png", "Connect to your counter", "Scan a code once to pair the phone"),
]

def font(size, bold=False):
    for p in ["/System/Library/Fonts/Helvetica.ttc", "/Library/Fonts/Arial Bold.ttf" if bold else "/Library/Fonts/Arial.ttf"]:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size, index=1 if (bold and p.endswith(".ttc")) else 0)
            except Exception:
                pass
    return ImageFont.load_default()

def main(raw, out):
    os.makedirs(out, exist_ok=True)
    for i, (fn, title, sub) in enumerate(SHOTS, 1):
        im = Image.open(os.path.join(raw, fn)).convert("RGB")
        im = im.crop((4, 4, im.width - 4, im.height - 4))
        scale = 780 / im.width
        im = im.resize((780, round(im.height * scale)), Image.LANCZOS)
        r = 56
        mask = Image.new("L", im.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, *im.size), r, fill=255)
        canvas = Image.new("RGB", (W, H), TEAL)
        d = ImageDraw.Draw(canvas)
        for fnt, text, y, col in [(font(82, True), title, 120, "white"), (font(44), sub, 235, (178, 223, 219))]:
            w = d.textlength(text, font=fnt)
            d.text(((W - w) / 2, y), text, font=fnt, fill=col)
        x, y = (W - im.width) // 2, 340
        d.rounded_rectangle((x - 14, y - 14, x + im.width + 14, y + im.height + 14), r + 14, fill=(20, 30, 28))
        canvas.paste(im, (x, y), mask)
        canvas.save(os.path.join(out, f"{i:02d}.png"))
        print("wrote", i, fn)

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
