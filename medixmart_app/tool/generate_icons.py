#!/usr/bin/env python3
"""Generate production Windows, Android, and Web app icons for Medixmart Plus.

Source of truth: assets/images/brand_emblem.png

Usage (from medixmart_app/):
    python tool/generate_icons.py
"""

from __future__ import annotations

from pathlib import Path
import sys

try:
    from PIL import Image, ImageChops, ImageDraw
except ImportError as exc:
    sys.stderr.write(
        "Pillow is required to generate icons. Install with: pip install pillow\n"
    )
    raise SystemExit(1) from exc


APP_ROOT = Path(__file__).resolve().parent.parent
SOURCE_EMBLEM = APP_ROOT / "assets" / "images" / "brand_emblem.png"

WINDOWS_ICO = APP_ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
WINDOWS_ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]

ANDROID_RES = APP_ROOT / "android" / "app" / "src" / "main" / "res"
ANDROID_LEGACY_SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}
ANDROID_ADAPTIVE_FG_SIZES = {
    "mipmap-mdpi": 108,
    "mipmap-hdpi": 162,
    "mipmap-xhdpi": 216,
    "mipmap-xxhdpi": 324,
    "mipmap-xxxhdpi": 432,
}

WEB_ROOT = APP_ROOT / "web"


def extract_circular_emblem(source_path: Path) -> Image.Image:
    """Crop white outer margin and apply a supersampled anti-aliased circular mask."""
    if not source_path.is_file():
        raise FileNotFoundError(f"Brand emblem not found: {source_path}")

    img = Image.open(source_path).convert("RGBA")

    # Detect non-white emblem bounding box (robust against JPEG compression near #FFFFFF).
    white_bg = Image.new("RGB", img.size, (255, 255, 255))
    diff = ImageChops.difference(img.convert("RGB"), white_bg).convert("L")
    mask_non_white = diff.point(lambda p: 255 if p > 18 else 0)
    bbox = mask_non_white.getbbox()
    if bbox is None:
        raise ValueError(f"Could not detect emblem content in {source_path}")

    left, top, right, bottom = bbox
    width = right - left
    height = bottom - top
    side = max(width, height)
    cx = (left + right) / 2.0
    cy = (top + bottom) / 2.0

    crop_left = int(round(cx - side / 2.0))
    crop_top = int(round(cy - side / 2.0))
    cropped = img.crop((crop_left, crop_top, crop_left + side, crop_top + side))

    # Apply a 4x supersampled circular mask slightly inset (0.5%) to remove JPEG white halo.
    scale = 4
    hi_size = side * scale
    inset = max(2, int(round(hi_size * 0.004)))
    circle_mask = Image.new("L", (hi_size, hi_size), 0)
    draw = ImageDraw.Draw(circle_mask)
    draw.ellipse((inset, inset, hi_size - inset - 1, hi_size - inset - 1), fill=255)
    circle_mask = circle_mask.resize((side, side), Image.Resampling.LANCZOS)

    result = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    result.paste(cropped, (0, 0), circle_mask)
    return result


def render_centered(
    emblem: Image.Image,
    canvas_size: int,
    fill_ratio: float,
    background: tuple[int, int, int, int] = (0, 0, 0, 0),
) -> Image.Image:
    """Place the circular emblem centered on a square canvas at the given fill ratio."""
    canvas = Image.new("RGBA", (canvas_size, canvas_size), background)
    emblem_size = max(1, int(round(canvas_size * fill_ratio)))
    resized = emblem.resize((emblem_size, emblem_size), Image.Resampling.LANCZOS)
    offset = (canvas_size - emblem_size) // 2
    canvas.alpha_composite(resized, (offset, offset))
    return canvas


def main() -> None:
    emblem = extract_circular_emblem(SOURCE_EMBLEM)
    print(f"Loaded circular emblem ({emblem.width}x{emblem.height}) from {SOURCE_EMBLEM}")

    # 1. Windows multi-resolution ICO
    WINDOWS_ICO.parent.mkdir(parents=True, exist_ok=True)
    ico_master = render_centered(emblem, 256, fill_ratio=0.96)
    ico_master.save(WINDOWS_ICO, format="ICO", sizes=WINDOWS_ICO_SIZES)
    print(f"Generated {WINDOWS_ICO.relative_to(APP_ROOT)} ({len(WINDOWS_ICO_SIZES)} sizes)")

    # 2. Android legacy mipmap icons (pre-API 26 & fallback)
    for folder, size in ANDROID_LEGACY_SIZES.items():
        out_path = ANDROID_RES / folder / "ic_launcher.png"
        out_path.parent.mkdir(parents=True, exist_ok=True)
        render_centered(emblem, size, fill_ratio=0.92).save(out_path, format="PNG", optimize=True)
        print(f"Generated {out_path.relative_to(APP_ROOT)} ({size}x{size})")

    # 3. Android adaptive icon foregrounds (safe-zone padded: 62% inside 108dp canvas)
    for folder, size in ANDROID_ADAPTIVE_FG_SIZES.items():
        out_path = ANDROID_RES / folder / "ic_launcher_foreground.png"
        out_path.parent.mkdir(parents=True, exist_ok=True)
        render_centered(emblem, size, fill_ratio=0.62).save(out_path, format="PNG", optimize=True)
        print(f"Generated {out_path.relative_to(APP_ROOT)} ({size}x{size})")

    # 4. Web favicon and PWA icons
    web_icons_dir = WEB_ROOT / "icons"
    web_icons_dir.mkdir(parents=True, exist_ok=True)

    favicon_path = WEB_ROOT / "favicon.png"
    render_centered(emblem, 32, fill_ratio=0.96).save(favicon_path, format="PNG", optimize=True)
    print(f"Generated {favicon_path.relative_to(APP_ROOT)} (32x32)")

    for size in (192, 512):
        icon_path = web_icons_dir / f"Icon-{size}.png"
        render_centered(emblem, size, fill_ratio=0.92).save(icon_path, format="PNG", optimize=True)
        print(f"Generated {icon_path.relative_to(APP_ROOT)} ({size}x{size})")

        maskable_path = web_icons_dir / f"Icon-maskable-{size}.png"
        render_centered(
            emblem,
            size,
            fill_ratio=0.72,
            background=(255, 255, 255, 255),
        ).save(maskable_path, format="PNG", optimize=True)
        print(f"Generated {maskable_path.relative_to(APP_ROOT)} ({size}x{size})")

    print("All Medixmart Plus platform icons generated successfully.")


if __name__ == "__main__":
    main()
