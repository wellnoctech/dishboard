#!/usr/bin/env python3
"""Draws the DishBoard counter's Windows branding: the app/exe icon (multi-size
.ico) and the installer wizard images. Run: python3 scripts/make_counter_assets.py
Needs Pillow. Same cloche mark as the waiter app, so the two read as one family."""
import pathlib
from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
RUNNER_RES = ROOT / "apps/counter/windows/runner/resources"
INSTALLER = ROOT / "apps/counter/installer"

TEAL = (0, 105, 92)
TEAL_DARK = (0, 77, 64)
WHITE = (255, 255, 255)
AMBER = (255, 193, 7)
SS = 4


def cloche(size):
    """Serving dome on a plate, transparent background (108 unit canvas)."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = s / 108.0
    cx = 54 * u
    top, base = 33 * u, 66 * u
    d.pieslice([27 * u, top, 81 * u, top + 2 * (base - top)], 180, 360, fill=WHITE)
    d.ellipse([cx - 4.2 * u, 27 * u, cx + 4.2 * u, 35.4 * u], fill=WHITE)
    d.rounded_rectangle([22 * u, 66 * u, 86 * u, 71.5 * u], radius=2.75 * u, fill=WHITE)
    d.arc([33 * u, 40 * u, 75 * u, 40 * u + 2 * 26 * u], 200, 245, fill=TEAL, width=int(2.6 * u))
    d.ellipse([71 * u, 36 * u, 79 * u, 44 * u], fill=AMBER)
    return img.resize((size, size), Image.LANCZOS)


def app_icon(size):
    """Teal rounded square with the cloche, filling most of the tile."""
    s = size * SS
    base = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(base)
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.2), fill=TEAL)
    big = cloche(s).resize((int(s * 1.3), int(s * 1.3)), Image.LANCZOS)
    off = (s - big.width) // 2
    base.alpha_composite(big, (off, off))
    return base.resize((size, size), Image.LANCZOS)


def font(size, bold=False):
    for p in ["/System/Library/Fonts/Avenir Next.ttc", "/System/Library/Fonts/HelveticaNeue.ttc",
              "/System/Library/Fonts/Helvetica.ttc"]:
        try:
            return ImageFont.truetype(p, size, index=(1 if bold and "Avenir" in p else 0))
        except Exception:
            continue
    return ImageFont.load_default()


# --- app_icon.ico: 16..256, used by the exe, taskbar and installer ---------
sizes = [16, 24, 32, 48, 64, 128, 256]
master = app_icon(256)
RUNNER_RES.mkdir(parents=True, exist_ok=True)
master.save(RUNNER_RES / "app_icon.ico", format="ICO", sizes=[(n, n) for n in sizes])

# --- installer wizard images ---------------------------------------------
# Large side image 164x314 (Inno's classic size, scaled for high DPI)
W, H = 164 * 2, 314 * 2
side = Image.new("RGB", (W, H), TEAL)
d = ImageDraw.Draw(side)
for y in range(H):
    t = y / H
    c = tuple(int(TEAL[j] * (1 - t) + TEAL_DARK[j] * t) for j in range(3))
    d.line([(0, y), (W, y)], fill=c)
ic = app_icon(180).convert("RGBA")
side.paste(ic, ((W - 180) // 2, 70), ic)
d.text((W // 2, 300), "DishBoard", font=font(46, True), fill=WHITE, anchor="mm")
d.text((W // 2, 350), "Restaurant counter", font=font(26), fill=(178, 223, 219), anchor="mm")
side.resize((164, 314), Image.LANCZOS).save(INSTALLER / "wizard-large.bmp")

small = app_icon(110).convert("RGBA")
bg = Image.new("RGB", (110, 110), WHITE)
bg.paste(small, (0, 0), small)
bg.resize((55, 55), Image.LANCZOS).save(INSTALLER / "wizard-small.bmp")
# --- in-app logo for the navigation rail ---------------------------------
ASSETS = ROOT / "apps/counter/assets"
ASSETS.mkdir(parents=True, exist_ok=True)
app_icon(128).save(ASSETS / "logo.png")
print("counter assets written")
