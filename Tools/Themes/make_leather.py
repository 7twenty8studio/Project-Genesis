#!/usr/bin/env python3
"""Builds the Leather Bound theme's pictures (VRS-26, Founders only).

The originals in Tools/Themes/Originals are Runway illustrations approved for
the theme (30 November 2026): leather.png (one page of an open leather-bound
Bible, for tall reading areas) and leather-wide.png (the open book's two
pages, for areas wider than tall: iPad sideways, the open iPhone Duo, the
two-page spread). Kept untouched; this script writes:

- ThemeSceneLeather / ThemeSceneLeatherWide: the pictures (JPEG). The wide
  one's plain white surround is painted the leather's dark colour, so nothing
  white ever shows past the book.
- ThemeSceneLeatherGilt / ThemeSceneLeatherWideGilt: where the gilt page
  edges and gold corners are (white with alpha, half size), for the slow
  glint that runs along them with Gentle Motion (`LeatherBound` in Swift).

It prints the cream page's bounds as shares of each picture; they're
mirrored in `LeatherBound` (Genesis/Core/Settings/LeatherBound.swift).

Run: python3 Tools/Themes/make_leather.py
"""
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
ORIGINALS = ROOT / "Tools/Themes/Originals"
ASSETS = ROOT / "Genesis/Resources/Assets.xcassets"

# The leather's darkest brown, for the wide picture's surround.
SURROUND = (52, 30, 22)


def imageset(name: str, filename: str, image: Image.Image, **save) -> None:
    folder = ASSETS / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    for old in folder.iterdir():
        if old.name != "Contents.json":
            old.unlink()
    image.save(folder / filename, **save)
    (folder / "Contents.json").write_text(
        '{\n  "images" : [\n    {\n      "filename" : "%s",\n      "idiom" : "universal"\n    }\n  ],\n'
        '  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}\n' % filename
    )


def paint_surround(rgb: np.ndarray) -> np.ndarray:
    """Near-white pixels joined to the picture's edge become the leather's dark colour."""
    h, w, _ = rgb.shape
    light = (rgb.min(axis=2) > 225) & (rgb.max(axis=2) - rgb.min(axis=2) < 24)
    seen = np.zeros((h, w), dtype=bool)
    queue = deque()
    for x in range(w):
        for y in (0, h - 1):
            if light[y, x] and not seen[y, x]:
                seen[y, x] = True
                queue.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if light[y, x] and not seen[y, x]:
                seen[y, x] = True
                queue.append((y, x))
    while queue:
        y, x = queue.popleft()
        for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and light[ny, nx] and not seen[ny, nx]:
                seen[ny, nx] = True
                queue.append((ny, nx))
    # Grow the region a little, so the anti-aliased rim goes too.
    mask = Image.fromarray((seen * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.5))
    alpha = np.asarray(mask).astype(np.float64)[..., None] / 255
    return rgb * (1 - alpha) + np.array(SURROUND, dtype=np.float64) * alpha


def cream_bounds(rgb: np.ndarray, column: float) -> tuple[float, float, float, float]:
    """The cream page's top and bottom (along `column`, a share of the width)
    and its left and right (along the middle row), as shares of the picture."""
    h, w, _ = rgb.shape
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    cream = (r > 205) & (g > 185) & (b > 150) & (r - b < 75)
    col = cream[:, int(column * w)]
    row = cream[h // 2]
    ys, xs = np.where(col)[0], np.where(row)[0]
    return ys.min() / h, (ys.max() + 1) / h, xs.min() / w, (xs.max() + 1) / w


def gilt_mask(rgb: np.ndarray) -> Image.Image:
    """Gold: warm, saturated and fairly bright (the gilt edges and corners)."""
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    gold = (r > 150) & (g > 105) & (r - b > 85) & (g - b > 45) & (r - g < 90)
    alpha = Image.fromarray((gold * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2))
    h, w = gold.shape
    white = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    white.putalpha(alpha)
    return white.resize((w // 2, h // 2), Image.LANCZOS)


def main() -> None:
    tall = np.asarray(Image.open(ORIGINALS / "leather.png").convert("RGB")).astype(np.float64)
    wide = paint_surround(np.asarray(Image.open(ORIGINALS / "leather-wide.png").convert("RGB")).astype(np.float64))

    imageset("ThemeSceneLeather", "scene-leather.jpg", Image.fromarray(tall.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherWide", "scene-leather-wide.jpg", Image.fromarray(wide.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherGilt", "scene-leather-gilt.png", gilt_mask(tall), optimize=True)
    imageset("ThemeSceneLeatherWideGilt", "scene-leather-wide-gilt.png", gilt_mask(wide), optimize=True)

    print("tall cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(tall, 0.5)])
    print("wide cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(wide, 0.25)])
    print("Leather Bound pictures written to", ASSETS)


if __name__ == "__main__":
    main()
