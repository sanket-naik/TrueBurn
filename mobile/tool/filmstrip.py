#!/usr/bin/env python3
"""Lay captured frames out as filmstrips, one sheet per scenario.

    python3 tool/filmstrip.py build/filmstrip            # every scenario
    python3 tool/filmstrip.py build/filmstrip failed     # one
    python3 tool/filmstrip.py build/filmstrip failed --every 2 --cols 8

Frames come from test/filmstrip_test.dart, one per 1/30s of animation time. Each tile is
stamped with its time in seconds, because the questions worth asking of an
animation are about WHEN — when does the button exist, when does the third star
land — and a frame number makes you do arithmetic to answer them.

`--compare DIR` puts a second capture's sheet directly underneath, frame for
frame, for before/after.
"""
import argparse, os, sys
from PIL import Image, ImageDraw, ImageFont

STEP = 1.0 / 30.0


def font(size):
    for p in ("/System/Library/Fonts/SFNSMono.ttf", "/System/Library/Fonts/Menlo.ttc",
              "/Library/Fonts/Arial.ttf"):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except OSError:
                pass
    return ImageFont.load_default()


def frames(d):
    return sorted(f for f in os.listdir(d) if f.endswith((".jpg", ".png")))


def sheet(d, every, cols, tile_w, label):
    fs = frames(d)[::every]
    if not fs:
        return None
    first = Image.open(os.path.join(d, fs[0]))
    tile_h = int(tile_w * first.height / first.width)
    rows = (len(fs) + cols - 1) // cols
    pad, head = 6, 26
    img = Image.new("RGB", (cols * (tile_w + pad) + pad, head + rows * (tile_h + pad) + pad),
                    (12, 12, 14))
    dr = ImageDraw.Draw(img)
    dr.text((pad, 5), label, fill=(230, 230, 230), font=font(15))
    f12 = font(11)
    for i, f in enumerate(fs):
        im = Image.open(os.path.join(d, f)).resize((tile_w, tile_h), Image.LANCZOS)
        x = pad + (i % cols) * (tile_w + pad)
        y = head + (i // cols) * (tile_h + pad)
        img.paste(im, (x, y))
        n = int(f[1:4]) if f[1:4].isdigit() else i * every
        t = f"{n * STEP:.2f}s"
        dr.rectangle((x, y, x + 46, y + 15), fill=(0, 0, 0))
        dr.text((x + 3, y + 1), t, fill=(255, 210, 120), font=f12)
    return img


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("only", nargs="*")
    ap.add_argument("--every", type=int, default=3, help="keep every Nth frame (3 = 0.1s)")
    ap.add_argument("--cols", type=int, default=10)
    ap.add_argument("--tile", type=int, default=120)
    ap.add_argument("--compare", help="a second capture root, drawn underneath")
    a = ap.parse_args()

    names = a.only or sorted(n for n in os.listdir(a.root)
                             if os.path.isdir(os.path.join(a.root, n)))
    out = os.path.join(a.root, "_sheets")
    os.makedirs(out, exist_ok=True)
    for n in names:
        top = sheet(os.path.join(a.root, n), a.every, a.cols, a.tile, f"{n}  —  {a.root}")
        if top is None:
            print(f"  {n}: no frames"); continue
        if a.compare and os.path.isdir(os.path.join(a.compare, n)):
            bot = sheet(os.path.join(a.compare, n), a.every, a.cols, a.tile, f"{n}  —  {a.compare}")
            if bot:
                both = Image.new("RGB", (max(top.width, bot.width), top.height + bot.height + 10), (60, 20, 20))
                both.paste(top, (0, 0)); both.paste(bot, (0, top.height + 10))
                top = both
        p = os.path.join(out, f"{n}.png")
        top.save(p)
        print(f"  {n}: {p}")


if __name__ == "__main__":
    sys.exit(main())
