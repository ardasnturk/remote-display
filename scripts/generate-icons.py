#!/usr/bin/env python3
"""Draws the Remote Display icon (a Mac window reaching a phone) and writes every asset-catalog image.

Run from the repository root:  python3 scripts/generate-icons.py
Requires Pillow. Output is deterministic, so the PNGs are committed.
"""
import json
import os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SS = 4

TOP = (24, 44, 96)
BOTTOM = (8, 12, 30)
WINDOW = (240, 244, 255)
BAR = (196, 208, 236)
ACCENT = (86, 214, 255)
ACCENT_2 = (140, 120, 255)
PHONE = (16, 22, 44)


def gradient(size, top, bottom):
    image = Image.new("RGB", (size, size), top)
    draw = ImageDraw.Draw(image)
    for y in range(size):
        t = y / (size - 1)
        draw.line([(0, y), (size, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return image


def master(size):
    big = size * SS
    image = gradient(big, TOP, BOTTOM).convert("RGBA")
    u = big / 100.0

    # Soft glow behind the window.
    glow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([18 * u, 16 * u, 82 * u, 74 * u], fill=ACCENT + (90,))
    image.alpha_composite(glow.filter(ImageFilter.GaussianBlur(14 * u)))

    draw = ImageDraw.Draw(image)
    # The Mac window.
    wx1, wy1, wx2, wy2 = 14 * u, 20 * u, 78 * u, 66 * u
    draw.rounded_rectangle([wx1, wy1, wx2, wy2], radius=6 * u, fill=WINDOW)
    draw.rounded_rectangle([wx1, wy1, wx2, wy1 + 9 * u], radius=6 * u, fill=BAR)
    draw.rectangle([wx1, wy1 + 5 * u, wx2, wy1 + 9 * u], fill=BAR)
    for i, color in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
        cx = wx1 + (6 + i * 5) * u
        cy = wy1 + 4.6 * u
        draw.ellipse([cx - 1.7 * u, cy - 1.7 * u, cx + 1.7 * u, cy + 1.7 * u], fill=color)
    # Content lines in the window.
    for i, width in enumerate([40, 30, 36, 22]):
        y = wy1 + (16 + i * 8) * u
        draw.rounded_rectangle([wx1 + 7 * u, y, wx1 + (7 + width) * u, y + 3.4 * u], radius=1.7 * u, fill=(206, 216, 240))

    # The phone, in front, showing the same window in accent colors.
    px1, py1, px2, py2 = 58 * u, 38 * u, 86 * u, 86 * u
    shadow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([px1 + 1 * u, py1 + 2 * u, px2 + 1 * u, py2 + 2 * u], radius=6 * u, fill=(0, 0, 0, 150))
    image.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(3 * u)))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle([px1, py1, px2, py2], radius=6 * u, fill=PHONE)
    sx1, sy1, sx2, sy2 = px1 + 2.4 * u, py1 + 2.4 * u, px2 - 2.4 * u, py2 - 2.4 * u
    screen = gradient(int(sx2 - sx1), ACCENT, ACCENT_2).resize((int(sx2 - sx1), int(sy2 - sy1)))
    mask = Image.new("L", screen.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, screen.size[0] - 1, screen.size[1] - 1], radius=int(4 * u), fill=255)
    image.paste(screen, (int(sx1), int(sy1)), mask)
    draw = ImageDraw.Draw(image)
    for i, width in enumerate([14, 10, 12]):
        y = sy1 + (10 + i * 7) * u
        draw.rounded_rectangle([sx1 + 3 * u, y, sx1 + (3 + width) * u, y + 2.6 * u], radius=1.3 * u, fill=(255, 255, 255, 220))
    draw.rounded_rectangle([sx1 + 3 * u, sy1 + 3 * u, sx2 - 3 * u, sy1 + 6 * u], radius=1.5 * u, fill=(255, 255, 255, 140))

    return image.resize((size, size), Image.LANCZOS)


def save(image, path, size, rounded=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = image.resize((size, size), Image.LANCZOS)
    if rounded:
        # macOS icons carry their own shape and margin.
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        inset = round(size * 0.098)
        inner = size - 2 * inset
        body = image.resize((inner, inner), Image.LANCZOS)
        mask = Image.new("L", (inner * 4, inner * 4), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, inner * 4 - 1, inner * 4 - 1], radius=int(inner * 4 * 0.225), fill=255)
        mask = mask.resize((inner, inner), Image.LANCZOS)
        canvas.paste(body, (inset, inset), mask)
        out = canvas
    else:
        out = out.convert("RGB")
    out.save(path)


def main():
    icon = master(1024)
    mac_set = os.path.join(ROOT, "RemoteDisplayMac/Resources/Assets.xcassets/AppIcon.appiconset")
    images = []
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = points * scale
            name = f"icon_{points}x{points}{'@2x' if scale == 2 else ''}.png"
            save(icon, os.path.join(mac_set, name), px, rounded=True)
            images.append({"idiom": "mac", "size": f"{points}x{points}", "scale": f"{scale}x", "filename": name})
    with open(os.path.join(mac_set, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"version": 1, "author": "xcode"}}, f, indent=2)

    ios_set = os.path.join(ROOT, "RemoteDisplayiOS/Resources/Assets.xcassets/AppIcon.appiconset")
    save(icon, os.path.join(ios_set, "icon-1024.png"), 1024)
    with open(os.path.join(ios_set, "Contents.json"), "w") as f:
        json.dump({"images": [{"idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "icon-1024.png"}],
                   "info": {"version": 1, "author": "xcode"}}, f, indent=2)

    glyph = os.path.join(ROOT, "RemoteDisplayiOS/Resources/Assets.xcassets/Glyph.imageset")
    save(icon, os.path.join(glyph, "glyph.png"), 512)
    with open(os.path.join(glyph, "Contents.json"), "w") as f:
        json.dump({"images": [{"idiom": "universal", "filename": "glyph.png"}], "info": {"version": 1, "author": "xcode"}}, f, indent=2)

    for catalog in ("RemoteDisplayMac", "RemoteDisplayiOS"):
        base = os.path.join(ROOT, catalog, "Resources/Assets.xcassets")
        with open(os.path.join(base, "Contents.json"), "w") as f:
            json.dump({"info": {"version": 1, "author": "xcode"}}, f, indent=2)
        accent = os.path.join(base, "AccentColor.colorset")
        os.makedirs(accent, exist_ok=True)
        with open(os.path.join(accent, "Contents.json"), "w") as f:
            json.dump({"colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {
                "red": "0.235", "green": "0.620", "blue": "1.000", "alpha": "1.000"}}}], "info": {"version": 1, "author": "xcode"}}, f, indent=2)

    save(icon, os.path.join(ROOT, "docs/icon.png"), 512, rounded=True)
    save(icon, os.path.join(ROOT, "site/assets/icon.png"), 512, rounded=True)
    save(icon, os.path.join(ROOT, "site/assets/favicon.png"), 64, rounded=True)


if __name__ == "__main__":
    main()
