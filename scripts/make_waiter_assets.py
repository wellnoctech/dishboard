#!/usr/bin/env python3
"""Draws the DishBoard Waiter icon (all Android sizes), the Play Store icon and
the feature graphic. Run: python3 scripts/make_waiter_assets.py
Needs Pillow. Output goes to apps/waiter/android/.../res and apps/waiter/store."""
import pathlib
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "apps/waiter/android/app/src/main/res"
STORE = ROOT / "apps/waiter/store"
STORE.mkdir(parents=True, exist_ok=True)

TEAL = (0, 105, 92)        # 0xFF00695C, the app's brand colour
TEAL_DARK = (0, 77, 64)
WHITE = (255, 255, 255)
AMBER = (255, 193, 7)
SS = 4                      # supersampling


def cloche(size, with_bg=None):
    """A serving dome on a plate, centred, inside the adaptive-icon safe zone."""
    s = size * SS
    img = Image.new("RGBA", (s, s), with_bg or (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = s / 108.0  # 108 dp adaptive canvas; the safe circle is 66 dp wide

    # dome: half ellipse
    cx = 54 * u
    top, base = 33 * u, 66 * u
    left, right = 27 * u, 81 * u
    d.pieslice([left, top, right, top + 2 * (base - top)], 180, 360, fill=WHITE)
    # handle knob
    d.ellipse([cx - 4.2 * u, 27 * u, cx + 4.2 * u, 35.4 * u], fill=WHITE)
    # plate
    d.rounded_rectangle([22 * u, 66 * u, 86 * u, 71.5 * u], radius=2.75 * u, fill=WHITE)
    # a highlight on the dome
    d.arc([33 * u, 40 * u, 75 * u, 40 * u + 2 * 26 * u], 200, 245, fill=TEAL, width=int(2.6 * u))
    # order tick accent (amber dot)
    d.ellipse([71 * u, 36 * u, 79 * u, 44 * u], fill=AMBER)
    return img.resize((size, size), Image.LANCZOS)


def legacy_icon(size):
    """Pre-Android 8 icon: rounded teal square with the cloche."""
    s = size * SS
    base = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(base)
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.22), fill=TEAL)
    fg = cloche(size * SS).resize((s, s), Image.LANCZOS)
    # the cloche is drawn for the 66dp safe zone, enlarge it a touch
    scale = 1.25
    big = fg.resize((int(s * scale), int(s * scale)), Image.LANCZOS)
    off = (s - big.width) // 2
    base.alpha_composite(big, (off, off))
    return base.resize((size, size), Image.LANCZOS)


def round_icon(size):
    s = size * SS
    base = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(base).ellipse([0, 0, s - 1, s - 1], fill=TEAL)
    fg = cloche(size * SS)
    big = fg.resize((int(s * 1.2), int(s * 1.2)), Image.LANCZOS)
    off = (s - big.width) // 2
    base.alpha_composite(big, (off, off))
    return base.resize((size, size), Image.LANCZOS)


def save(img, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)


# --- Android launcher resources ------------------------------------------
dpi = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for name, k in dpi.items():
    save(cloche(int(108 * k)), RES / f"mipmap-{name}/ic_launcher_foreground.png")
    save(legacy_icon(int(48 * k)), RES / f"mipmap-{name}/ic_launcher.png")
    save(round_icon(int(48 * k)), RES / f"mipmap-{name}/ic_launcher_round.png")
    # monochrome layer for themed icons (Android 13+)
    mono = cloche(int(108 * k))
    px = mono.load()
    for y in range(mono.height):
        for x in range(mono.width):
            r, g, b, a = px[x, y]
            if a:
                px[x, y] = (0, 0, 0, a)
    save(mono, RES / f"mipmap-{name}/ic_launcher_monochrome.png")

(RES / "values").mkdir(parents=True, exist_ok=True)
(RES / "values/ic_launcher_background.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#00695C</color>\n</resources>\n')
(RES / "mipmap-anydpi-v26").mkdir(exist_ok=True)
adaptive = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
    '</adaptive-icon>\n')
(RES / "mipmap-anydpi-v26/ic_launcher.xml").write_text(adaptive)
(RES / "mipmap-anydpi-v26/ic_launcher_round.xml").write_text(adaptive)

# --- Play Store icon 512x512 (full square; Google rounds it) --------------
s = 512 * SS
play = Image.new("RGBA", (s, s), TEAL + (255,))
fg = cloche(512 * SS)
big = fg.resize((int(s * 1.3), int(s * 1.3)), Image.LANCZOS)
off = (s - big.width) // 2
play.alpha_composite(big, (off, off))
play = play.resize((512, 512), Image.LANCZOS).convert("RGB")
play.save(STORE / "icon-512.png", optimize=True)


# --- Feature graphic 1024x500 --------------------------------------------
def font(size, bold=False):
    for p in ["/System/Library/Fonts/Avenir Next.ttc", "/System/Library/Fonts/HelveticaNeue.ttc",
              "/System/Library/Fonts/Helvetica.ttc"]:
        try:
            return ImageFont.truetype(p, size, index=(1 if bold and "Avenir" in p else 0))
        except Exception:
            continue
    return ImageFont.load_default()


W, H = 1024, 500
fgimg = Image.new("RGB", (W * 2, H * 2), TEAL)
d = ImageDraw.Draw(fgimg)
for i in range(H * 2):  # soft vertical gradient
    t = i / (H * 2)
    c = tuple(int(TEAL[j] * (1 - t) + TEAL_DARK[j] * t) for j in range(3))
    d.line([(0, i), (W * 2, i)], fill=c)
K = 2  # the canvas is drawn at 2x
icon = play.resize((300 * K, 300 * K), Image.LANCZOS).convert("RGBA")
mask = Image.new("L", icon.size, 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, icon.width - 1, icon.height - 1], radius=68 * K, fill=255)
shadow = Image.new("RGBA", (400 * K, 400 * K), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([30 * K, 36 * K, 330 * K, 336 * K], radius=68 * K, fill=(0, 0, 0, 90))
shadow = shadow.filter(ImageFilter.GaussianBlur(14 * K))
ix, iy = 70 * K, 100 * K
fgimg.paste(shadow, (ix - 30 * K, iy - 10 * K), shadow)
fgimg.paste(icon, (ix, iy), mask)
tx = 410 * K
d.text((tx, 235 * K), "DishBoard", font=font(100 * K, True), fill=WHITE, anchor="ls")
d.text((tx + 4 * K, 315 * K), "Waiter", font=font(72 * K), fill=(178, 223, 219), anchor="ls")
d.text((tx + 4 * K, 385 * K), "Take orders on your phone.", font=font(34 * K), fill=WHITE, anchor="ls")
d.text((tx + 4 * K, 430 * K), "Straight to the kitchen.", font=font(34 * K), fill=WHITE, anchor="ls")
fgimg.resize((W, H), Image.LANCZOS).save(STORE / "feature-graphic.png", optimize=True)
print("assets written")
