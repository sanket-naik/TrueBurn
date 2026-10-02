#!/usr/bin/env python3
"""Compose the Play Store phone screenshots from the app's own screens.

    FILMSTRIP_ONLY=store_1,store_2,store_3,store_4,store_5,store_6,store_7,store_8 \\
      flutter test --dart-define=FILMSTRIP=true test/filmstrip_test.dart
    python3 tool/store_shots.py            # -> build/store/*.png, 1080x1920

The screens are the real widgets, rendered by test/filmstrip_test.dart at the
emulator's own resolution (1080x2400) with a seeded five-week history — not
mock-ups — so the listing cannot drift from the app. This only adds what a phone's
system draws (the status bar and the gesture bar) and the listing chrome: the teal
field and a two-line headline, in the same layout as the 1.0 listing images.

Run the render before 8 pm: after it Today adds evening-only notices.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RAW = os.path.join(ROOT, "build", "store", "raw")
OUT = os.path.join(ROOT, "build", "store")
FONT = os.path.join(ROOT, "assets", "fonts", "Inter-SemiBold.ttf")

W, H = 1080, 1920
TOP, BOTTOM = 72, 60          # the insets the render left for the system bars

SHOTS = [
    ("1-today", "Your real burn,\nmeasured", False),
    ("2-weigh", "Weigh in with\none swipe", False),
    ("3-meals", "Your usual meals,\none tap away", False),
    ("4-fill", "Missed a meal?\nFill it in later", False),
    ("5-recipe", "Home cooking,\nas a recipe", False),
    ("6-check", "The engine\nchecks itself", False),
    ("7-reminders", "Reminders you answer\nfrom the lock screen", False),
    ("8-dark", "Easy on the eyes,\nday or night", True),
]

TEAL_TOP = (0x13, 0x7A, 0x67)
TEAL_BOTTOM = (0x0A, 0x4A, 0x3F)


def font(size):
    return ImageFont.truetype(FONT, size)


def field():
    """The teal ground: a vertical gradient with a soft light behind the phone."""
    img = Image.new("RGB", (W, H))
    px = img.load()
    for y in range(H):
        t = y / (H - 1)
        c = tuple(round(a + (b - a) * t) for a, b in zip(TEAL_TOP, TEAL_BOTTOM))
        for x in range(W):
            px[x, y] = c
    glow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glow).ellipse([W * 0.08, H * 0.30, W * 0.92, H * 0.95], fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(160))
    light = Image.new("RGB", (W, H), (0x2A, 0x9C, 0x84))
    return Image.composite(light, img, glow)


def system_bars(screen, dark):
    """What Android draws over an app: time and icons on top, the gesture pill below."""
    d = ImageDraw.Draw(screen, "RGBA")
    ink = (0xE9, 0xEF, 0xEC, 255) if dark else (0x14, 0x1C, 0x1A, 255)
    sw, sh = screen.size
    cy = TOP // 2 + 2
    d.text((62, cy), "9:41", font=font(34), fill=ink, anchor="lm")
    # battery
    bx, by, bw, bh = sw - 62 - 46, cy - 13, 46, 26
    d.rounded_rectangle([bx, by, bx + bw, by + bh], radius=6, outline=ink, width=3)
    d.rounded_rectangle([bx + 5, by + 5, bx + bw - 9, by + bh - 5], radius=3, fill=ink)
    d.rectangle([bx + bw + 2, cy - 6, bx + bw + 6, cy + 6], fill=ink)
    # signal: four rising bars
    sx = bx - 30 - 40
    for i in range(4):
        h = 8 + i * 6
        d.rectangle([sx + i * 10, cy + 13 - h, sx + i * 10 + 6, cy + 13], fill=ink)
    # wifi: a wedge of three arcs
    wx, wy = sx - 40, cy + 12
    for r in (30, 20, 10):
        d.pieslice([wx - r, wy - r, wx + r, wy + r], 225, 315, fill=ink if r == 10 else None,
                   outline=ink, width=4)
    # gesture pill
    pw = 210
    d.rounded_rectangle([sw / 2 - pw / 2, sh - BOTTOM / 2 - 6, sw / 2 + pw / 2, sh - BOTTOM / 2 + 6],
                        radius=6, fill=(ink[0], ink[1], ink[2], 200))
    return screen


def rounded(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0] - 1, img.size[1] - 1],
                                           radius=radius, fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def compose(name, headline, dark):
    src = os.path.join(RAW, name + ".png")
    screen = system_bars(Image.open(src).convert("RGB"), dark)
    img = field()
    d = ImageDraw.Draw(img)

    # Headline: two centred lines, as the 1.0 listing set them.
    f = font(66)
    y = 108
    for line in headline.split("\n"):
        d.text((W / 2, y), line, font=f, fill=(255, 255, 255), anchor="ma")
        y += 80

    # The phone: the screen at 700 wide keeps the whole of it on the canvas.
    pw = 700
    ph = round(screen.size[1] * pw / screen.size[0])
    px, py = (W - pw) // 2, H - ph - 44
    phone = rounded(screen.resize((pw, ph), Image.LANCZOS), 42)

    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([px + 6, py + 22, px + pw - 6, py + ph + 18],
                                             radius=46, fill=(0, 20, 16, 120))
    shadow = shadow.filter(ImageFilter.GaussianBlur(26))
    img = img.convert("RGBA")
    img.alpha_composite(shadow)
    img.alpha_composite(phone, (px, py))
    path = os.path.join(OUT, name + ".png")
    img.convert("RGB").save(path, optimize=True)
    return path


def main():
    missing = [n for n, _, _ in SHOTS if not os.path.exists(os.path.join(RAW, n + ".png"))]
    if missing:
        print("missing renders:", ", ".join(missing), "— run the store_* scenarios first")
        return 1
    for name, headline, dark in SHOTS:
        print(" ", compose(name, headline, dark))
    return 0


if __name__ == "__main__":
    sys.exit(main())
