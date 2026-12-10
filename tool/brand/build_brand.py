"""Builds every Markbit icon and splash asset from tool/brand/markbit.jpg.

Run from the repository root:  python tool/brand/build_brand.py
Needs Pillow, NumPy and OpenCV.
"""
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'tool' / 'brand' / 'markbit.jpg'

rgb = np.asarray(Image.open(SRC).convert('RGB')).astype(np.float32)
lum = rgb.mean(axis=2)

# Soft coverage from brightness (anti-aliased edges; the eyes and smile
# count as holes) and a hard silhouette with the holes filled.
soft = np.clip((lum - 45) / 150, 0, 1)
hard = (lum > 110).astype(np.uint8)
outside = (1 - hard).copy()
flood = np.zeros((outside.shape[0] + 2, outside.shape[1] + 2), np.uint8)
cv2.floodFill(outside, flood, (0, 0), 2)
filled = (outside != 2).astype(np.uint8)
inner = cv2.erode(filled, np.ones((3, 3), np.uint8), iterations=3)
alpha = np.maximum(soft, inner.astype(np.float32))

ys, xs = np.nonzero(filled)
x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
logo_w = x1 - x0


def canvas(pad: float):
    """Square crop around the logo with [pad] × its width of margin."""
    side = int(max(x1 - x0, y1 - y0) * (1 + 2 * pad))
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    return cx - side // 2, cy - side // 2, side


def crop(arr, box):
    left, top, side = box
    out = np.zeros((side, side) + arr.shape[2:], arr.dtype)
    sl = arr[max(top, 0):top + side, max(left, 0):left + side]
    out[max(-top, 0):max(-top, 0) + sl.shape[0],
        max(-left, 0):max(-left, 0) + sl.shape[1]] = sl
    return out


def save_rgba(color, a, path, size):
    img = np.dstack([color, np.clip(a * 255, 0, 255)]).astype(np.uint8)
    Image.fromarray(img, 'RGBA').resize((size, size), Image.LANCZOS).save(
        path, optimize=True)
    print(path.relative_to(ROOT), size)


# --- Splash layers: logo, inner rim light and outer halo, all aligned. ---
box = canvas(.32)
a = crop(alpha, box)
s = crop(soft, box)
color = crop(rgb, box)
# Eyes and smile stay dark ink; the rest of the logo is paper white.
ink = np.full_like(color, 14.0)
paper = np.where(s[..., None] > .5, color, ink)
brand = ROOT / 'assets' / 'brand'
brand.mkdir(parents=True, exist_ok=True)
save_rgba(paper, a, brand / 'markbit_logo.png', 768)

sigma_rim = logo_w * .05
rim = s * cv2.GaussianBlur(1 - s, (0, 0), sigma_rim)
rim = np.clip(rim / rim.max() * 1.6, 0, 1)
white = np.full_like(color, 255.0)
save_rgba(white, rim, brand / 'markbit_rim.png', 768)

halo = cv2.GaussianBlur(s, (0, 0), logo_w * .045)
halo = np.clip(halo / halo.max(), 0, 1) ** .55
save_rgba(white, halo, brand / 'markbit_halo.png', 768)

# --- App icon: the logo on a dark rounded tile. ---
tile_size = 1024
tile = Image.new('RGBA', (tile_size, tile_size), (0, 0, 0, 0))
ImageDraw.Draw(tile).rounded_rectangle(
    (0, 0, tile_size - 1, tile_size - 1), radius=int(tile_size * .22),
    fill=(14, 14, 16, 255))
mark_box = canvas(.0)
paper_full = np.where(soft[..., None] > .5, rgb, 14.0)
mark = np.dstack([crop(paper_full, mark_box),
                  crop(alpha, mark_box) * 255]).astype(np.uint8)
mark_img = Image.fromarray(mark, 'RGBA')
mark_side = int(tile_size * .64)
mark_img = mark_img.resize((mark_side, mark_side), Image.LANCZOS)
offset = (tile_size - mark_side) // 2
tile.alpha_composite(mark_img, (offset, offset + int(tile_size * .01)))

icon = ROOT / 'assets' / 'icon' / 'markbit.png'
tile.save(icon, optimize=True)
print(icon.relative_to(ROOT), tile_size)

ico = ROOT / 'windows' / 'runner' / 'resources' / 'app_icon.ico'
tile.save(ico, sizes=[(n, n) for n in (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)])
print(ico.relative_to(ROOT))

for folder, n in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144,
                  'xxxhdpi': 192}.items():
    path = ROOT / 'android' / 'app' / 'src' / 'main' / 'res' / f'mipmap-{folder}' / 'ic_launcher.png'
    tile.resize((n, n), Image.LANCZOS).save(path, optimize=True)
    print(path.relative_to(ROOT), n)

# --- macOS: Apple's icon grid, an 824px rounded tile with a soft shadow
# inside a transparent 1024px canvas. ---
mac_tile = 824
mac = Image.new('RGBA', (tile_size, tile_size), (0, 0, 0, 0))
shadow = Image.new('L', (tile_size, tile_size), 0)
inset = (tile_size - mac_tile) // 2
ImageDraw.Draw(shadow).rounded_rectangle(
    (inset, inset + 12, inset + mac_tile - 1, inset + mac_tile + 11),
    radius=185, fill=90)
shadow = shadow.filter(ImageFilter.GaussianBlur(14))
mac.paste((0, 0, 0, 255), (0, 0), shadow)
mac.alpha_composite(tile.resize((mac_tile, mac_tile), Image.LANCZOS), (inset, inset))
mac_dir = ROOT / 'macos' / 'Runner' / 'Assets.xcassets' / 'AppIcon.appiconset'
for n in (16, 32, 64, 128, 256, 512, 1024):
    path = mac_dir / f'app_icon_{n}.png'
    mac.resize((n, n), Image.LANCZOS).save(path, optimize=True)
    print(path.relative_to(ROOT), n)

# --- iOS: a full-bleed opaque square; the system applies the mask. ---
ios = Image.new('RGB', (tile_size, tile_size), (14, 14, 16))
ios.paste(mark_img, (offset, offset + int(tile_size * .01)), mark_img)
ios_dir = ROOT / 'ios' / 'Runner' / 'Assets.xcassets' / 'AppIcon.appiconset'
for path in sorted(ios_dir.glob('Icon-App-*.png')):
    points, scale = path.stem[len('Icon-App-'):].split('@')
    n = round(float(points.split('x')[0]) * int(scale.rstrip('x')))
    ios.resize((n, n), Image.LANCZOS).save(path, optimize=True)
    print(path.relative_to(ROOT), n)
