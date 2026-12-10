"""Builds assets/brand/welcome_cover.jpg, the cover of the starter note.

An abstract halftone field: dots sized by a soft, wave-like noise and tinted
from blue to violet over a deep night background, with the Markbit mark
glowing on the right. Run from the repository root: python tool/brand/build_cover.py
"""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H, SS = 1600, 600, 2  # supersampled for smooth dots
rng = np.random.default_rng(7)


def noise(w, h, scale, octaves=4):
    out = np.zeros((h, w))
    amp, total = 1.0, 0.0
    for o in range(octaves):
        gw, gh = int(w / scale * 2**o) + 2, int(h / scale * 2**o) + 2
        grid = rng.random((gh, gw))
        img = Image.fromarray((grid * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
        out += np.asarray(img, dtype=float) / 255 * amp
        total += amp
        amp *= 0.5
    return out / total


# Background: deep night with a blue glow from the left and violet on the right.
yy, xx = np.mgrid[0:H, 0:W]
bg = np.zeros((H, W, 3))
bg[:] = (9, 11, 18)
def glow(cx, cy, r, color, k):
    d = np.sqrt(((xx - cx) / r) ** 2 + ((yy - cy) / (r * .75)) ** 2)
    a = np.clip(1 - d, 0, 1) ** 2 * k
    return a[..., None] * np.array(color)
bg += glow(260, 140, 900, (40, 90, 220), .55)
bg += glow(1350, 420, 800, (110, 60, 200), .35)
bg += glow(1180, 300, 420, (40, 140, 255), .30)
img = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8)).resize((W * SS, H * SS), Image.BICUBIC)

# Halftone field shaped like slow waves.
step = 14
cols, rows = W // step + 2, H // step + 2
field = noise(cols, rows, 9, 4)
wave = np.sin(np.linspace(0, 3.2 * np.pi, cols))[None, :] * .18
ys = np.linspace(0, 1, rows)[:, None]
field = np.clip((field - .38) * 1.9 + wave + (ys - .25) * .55, 0, 1)
draw = ImageDraw.Draw(img, 'RGBA')
for r in range(rows):
    for c in range(cols):
        v = field[r, c]
        if v < .06:
            continue
        x, y = c * step + (step / 2 if r % 2 else 0), r * step
        t = c / cols
        col = (int(70 + 90 * t), int(140 - 40 * t), int(255 - 10 * t))
        rad = (1.0 + 4.6 * v ** 1.4) * SS
        alpha = int(60 + 150 * v)
        X, Y = x * SS, y * SS
        draw.ellipse((X - rad, Y - rad, X + rad, Y + rad), fill=col + (alpha,))

img = img.resize((W, H), Image.LANCZOS)

# The mark, softly glowing.
logo = Image.open('assets/brand/markbit_logo.png').convert('RGBA').resize((220, 220), Image.LANCZOS)
halo = Image.new('RGBA', (W, H), (0, 0, 0, 0))
lx, ly = 1180 - 110, 300 - 110
halo.paste(logo, (lx, ly), logo)
glow_layer = halo.filter(ImageFilter.GaussianBlur(28))
tint = Image.new('RGBA', (W, H), (70, 150, 255, 0))
tint.putalpha(glow_layer.split()[3].point(lambda a: int(a * .9)))
img = Image.alpha_composite(img.convert('RGBA'), tint)
img = Image.alpha_composite(img, halo)

img.convert('RGB').save('assets/brand/welcome_cover.jpg', quality=86, optimize=True, progressive=True)
print('assets/brand/welcome_cover.jpg')
