#!/usr/bin/env python3
"""Builds the Leather Bound theme's pictures (VRS-26, Founders only).

The originals in Tools/Themes/Originals are Runway illustrations approved for
the theme (30 November 2026): leather.png (one page of an open leather-bound
Bible, for tall reading areas) and leather-wide.png (the open book's two
pages, for areas wider than tall: iPad sideways, the open iPhone Duo, the
two-page spread), and, for reading areas closer to square (iPad, the iPhone
Duo), leather-ipad.png (one page, 3:4) and leather-ipad-wide.png (the whole
open book on leather, 4:3), approved 30 November 2026 so nothing of the book
is cropped there; and leather-single.png (one page centred on the leather,
4:3, the page running top to bottom) for a wide area showing one page of
text (scrolling, or the spread turned off), so no gutter runs through it. Kept untouched; this script writes:

- ThemeSceneLeather / ThemeSceneLeatherWide: the pictures (JPEG). The wide
  one's plain white surround is painted the leather's dark colour, so nothing
  white ever shows past the book.
- ThemeSceneLeatherPad / ThemeSceneLeatherPadWide / ThemeSceneLeatherSingle:
  the iPad and single-page pictures (JPEG, 2752 px on the long side).
- ThemeSceneLeather(Pad)(Wide)Gilt: where the gilt page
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


def load_scaled(name: str, size: tuple[int, int]) -> np.ndarray:
    return np.asarray(Image.open(ORIGINALS / name).convert("RGB").resize(size, Image.LANCZOS)).astype(np.float64)


def rules(rgb: np.ndarray) -> list[float]:
    """The open book's printed frame on its pages (thin dark rules on the
    cream), as shares of the picture: the head rules' bottom and the foot
    rules' top (along a quarter of the width), the outer rules' left and
    right, and the gutter's shadow (along the middle row)."""
    h, w, _ = rgb.shape
    cream_top, cream_bottom, _, _ = cream_bounds(rgb, 0.25)
    col = rgb[:, w // 4].mean(axis=1)
    dark = [y for y in np.where(col < 185)[0] if cream_top * h < y < cream_bottom * h]
    head = [y for y in dark if y < h / 2]
    foot = [y for y in dark if y > h / 2]
    row = rgb[h // 2].mean(axis=1)
    xs = np.where(row < 185)[0]
    left = [x for x in xs if 0.08 * w < x < 0.15 * w]
    right = [x for x in xs if 0.85 * w < x < 0.92 * w]
    gutter = [x for x in xs if 0.4 * w < x < 0.6 * w]
    return [round(v, 4) for v in ((max(head) + 1) / h, min(foot) / h, (max(left) + 1) / w, min(right) / w, min(gutter) / w, (max(gutter) + 1) / w)]


def main() -> None:
    tall = np.asarray(Image.open(ORIGINALS / "leather.png").convert("RGB")).astype(np.float64)
    wide = paint_surround(np.asarray(Image.open(ORIGINALS / "leather-wide.png").convert("RGB")).astype(np.float64))

    imageset("ThemeSceneLeather", "scene-leather.jpg", Image.fromarray(tall.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherWide", "scene-leather-wide.jpg", Image.fromarray(wide.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherGilt", "scene-leather-gilt.png", gilt_mask(tall), optimize=True)
    imageset("ThemeSceneLeatherWideGilt", "scene-leather-wide-gilt.png", gilt_mask(wide), optimize=True)

    pad = load_scaled("leather-ipad.png", (2055, 2752))
    pad_wide = load_scaled("leather-ipad-wide.png", (2752, 2055))
    imageset("ThemeSceneLeatherPad", "scene-leather-pad.jpg", Image.fromarray(pad.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherPadWide", "scene-leather-pad-wide.jpg", Image.fromarray(pad_wide.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherPadGilt", "scene-leather-pad-gilt.png", gilt_mask(pad), optimize=True)
    imageset("ThemeSceneLeatherPadWideGilt", "scene-leather-pad-wide-gilt.png", gilt_mask(pad_wide), optimize=True)

    single = load_scaled("leather-single.png", (2752, 2064))
    imageset("ThemeSceneLeatherSingle", "scene-leather-single.jpg", Image.fromarray(single.round().astype(np.uint8)), quality=86, optimize=True)
    imageset("ThemeSceneLeatherSingleGilt", "scene-leather-single-gilt.png", gilt_mask(single), optimize=True)

    print("tall cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(tall, 0.5)])
    print("wide cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(wide, 0.25)])
    print("pad cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(pad, 0.5)])
    print("pad wide cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(pad_wide, 0.25)])
    print("single cream (top, bottom, left, right):", [round(v, 4) for v in cream_bounds(single, 0.5)])
    print("pad wide rules (head bottom, foot top, left, right, gutter):", rules(pad_wide))
    print("Leather Bound pictures written to", ASSETS)


if __name__ == "__main__":
    main()
