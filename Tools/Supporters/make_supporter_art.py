#!/usr/bin/env python3
"""Builds the supporters' pictures (VRS-26).

The originals in Tools/Supporters/Originals are Runway illustrations the owner
approved on 30 November 2026, kept untouched:

- founder-seal-b.png: the gold Founder's seal (chosen to match the icon).
- supporter-seal.png: the copper Supporter's seal (anyone who tipped).
- founders-icon.png: the Founders' app icon, gold V on tooled leather.

This script writes into Genesis/Resources/Assets.xcassets:

- FounderSeal / SupporterSeal: the seals cut from their cream backdrop
  (transparent PNG, 512 px), shown beside a supporter's name.
- AppIcon-Founders: the leather tile cropped full bleed (iOS rounds it with its
  own, larger corner, so the picture's own corners never show).
- IconPreview-Founders: the 180 px preview for Settings › App Icon.

Run: python3 Tools/Supporters/make_supporter_art.py
"""
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
ORIGINALS = ROOT / "Tools/Supporters/Originals"
ASSETS = ROOT / "Genesis/Resources/Assets.xcassets"

# How far the Founder's ribbon reaches each side of the seal's centre (a share
# of its radius).
RIBBON_HALF_WIDTH = 0.335

# The icon's leather tile in founders-icon.png (left, top, right, bottom).
ICON_TILE = (76, 77, 947, 948)


def write_set(name: str, filename: str, image: Image.Image, kind: str = "imageset") -> None:
    folder = ASSETS / f"{name}.{kind}"
    folder.mkdir(parents=True, exist_ok=True)
    for old in folder.iterdir():
        if old.name != "Contents.json":
            old.unlink()
    image.save(folder / filename, optimize=True)
    if kind == "appiconset":
        entry = '      "filename" : "%s",\n      "idiom" : "universal",\n      "platform" : "ios",\n      "size" : "1024x1024"' % filename
    else:
        entry = '      "filename" : "%s",\n      "idiom" : "universal"' % filename
    (folder / "Contents.json").write_text(
        '{\n  "images" : [\n    {\n%s\n    }\n  ],\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n' % entry
    )


def disc_and_ribbon(kept: np.ndarray, rgb: np.ndarray, ribbon: bool) -> Image.Image:
    """The seal's disc, fitted to the edge on its upper left (where there's
    no shadow), plus any gold ribbon hanging below it, as a soft mask."""
    h, w = kept.shape
    ys, xs = np.nonzero(kept)
    cx, cy = (xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2
    inner = np.zeros_like(kept)
    inner[1:-1, 1:-1] = kept[1:-1, 1:-1] & kept[:-2, 1:-1] & kept[2:, 1:-1] & kept[1:-1, :-2] & kept[1:-1, 2:]
    by, bx = np.nonzero(kept & ~inner)
    upper_left = (bx < cx - 20) & (by < cy - 20)
    x, y = bx[upper_left].astype(np.float64), by[upper_left].astype(np.float64)
    # Algebraic circle fit: x² + y² + Dx + Ey + F = 0.
    a = np.column_stack([x, y, np.ones_like(x)])
    d, e, f = np.linalg.lstsq(a, -(x * x + y * y), rcond=None)[0]
    ox, oy = -d / 2, -e / 2
    radius = np.sqrt(ox * ox + oy * oy - f)
    gy, gx = np.mgrid[0:h, 0:w]
    distance = np.sqrt((gx - ox) ** 2 + (gy - oy) ** 2)
    disc = np.clip(radius - distance + 0.5, 0, 1)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    if not ribbon:
        return Image.fromarray((disc * 255).round().astype(np.uint8))
    # The ribbon is gold and hangs straight down from the seal's foot; its
    # shadow falls to the right, outside `RIBBON_HALF_WIDTH`.
    gold = (r - b > 70) & (g - b > 30)
    hanging = kept & gold & (gy > oy + radius * 0.7) & (np.abs(gx - ox) < radius * RIBBON_HALF_WIDTH)
    ribbon_mask = (
        Image.fromarray((hanging * 255).astype(np.uint8))
        .filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.MinFilter(9))
    )
    box = ((gy > oy + radius * 0.7) & (np.abs(gx - ox) < radius * RIBBON_HALF_WIDTH)).astype(np.uint8) * 255
    ribbon_mask = Image.fromarray(np.minimum(np.asarray(ribbon_mask), box)).filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.GaussianBlur(1))
    mask = np.maximum(disc, np.asarray(ribbon_mask).astype(np.float64) / 255)
    return Image.fromarray((mask * 255).round().astype(np.uint8))


def cut_seal(path: Path, ribbon: bool) -> Image.Image:
    """The cream backdrop joined to the picture's edge becomes transparent;
    the seal's soft shadow (down and to the right) goes with it, since only
    the round seal and its gold ribbon are kept (`disc_and_ribbon`)."""
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.int32)
    h, w, _ = rgb.shape
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    backdrop = (rgb.min(axis=2) > 95) & (r - b < 92) & (r - g < 40) & (g - b < 55)
    seen = np.zeros((h, w), dtype=bool)
    queue = deque()
    for x in range(w):
        for y in (0, h - 1):
            if backdrop[y, x] and not seen[y, x]:
                seen[y, x] = True
                queue.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if backdrop[y, x] and not seen[y, x]:
                seen[y, x] = True
                queue.append((y, x))
    while queue:
        y, x = queue.popleft()
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and backdrop[ny, nx] and not seen[ny, nx]:
                seen[ny, nx] = True
                queue.append((ny, nx))
    keep = disc_and_ribbon(~seen, rgb, ribbon)
    seal = Image.fromarray(rgb.astype(np.uint8)).convert("RGBA")
    seal.putalpha(keep)
    box = seal.getbbox()
    seal = seal.crop(box)
    # Square, centred, a little room around it.
    side = int(max(seal.size) * 1.04)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(seal, ((side - seal.width) // 2, (side - seal.height) // 2), seal)
    return canvas.resize((512, 512), Image.LANCZOS)


def main() -> None:
    write_set("FounderSeal", "founder-seal.png", cut_seal(ORIGINALS / "founder-seal-b.png", ribbon=True))
    write_set("SupporterSeal", "supporter-seal.png", cut_seal(ORIGINALS / "supporter-seal.png", ribbon=False))

    icon = Image.open(ORIGINALS / "founders-icon.png").convert("RGB").crop(ICON_TILE).resize((1024, 1024), Image.LANCZOS)
    write_set("AppIcon-Founders", "AppIcon-Founders.png", icon, kind="appiconset")
    write_set("IconPreview-Founders", "preview.png", icon.resize((180, 180), Image.LANCZOS))
    print("Supporters' pictures written to", ASSETS)


if __name__ == "__main__":
    main()
