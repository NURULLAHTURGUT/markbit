"""Builds assets/fonts/MarkbitIcons.ttf from stroke SVG icons.

Strokes are outlined with picosvg, then each icon becomes one glyph in the
Private Use Area so Flutter can show it through IconData like any other icon.

    python -m pip install picosvg fonttools
    python tool/build_icon_font.py
"""

from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import SVGPath
from picosvg.svg import SVG

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "tool" / "icons"
OUTPUT = ROOT / "assets" / "fonts" / "MarkbitIcons.ttf"
UPEM = 1024

# File name (without .svg) -> code point. Append only; never renumber.
ICONS = {
    "ai": 0xE000,
}


def glyph_for(svg_file: Path):
    pico = SVG.parse(str(svg_file)).topicosvg()
    view_box = pico.view_box()
    scale = UPEM / view_box.w
    pen = TTGlyphPen(None)
    # SVG y grows downwards; font y grows upwards with the baseline at 0.
    transform = (scale, 0, 0, -scale, -view_box.x * scale, UPEM + view_box.y * scale)
    SVGPath.fromstring(pico.tostring(), transform=transform).draw(
        Cu2QuPen(pen, max_err=1, reverse_direction=True)
    )
    return pen.glyph()


def main():
    order = [".notdef", *ICONS]
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    for name in ICONS:
        glyphs[name] = glyph_for(SOURCE / f"{name}.svg")

    fb = FontBuilder(UPEM, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap({code: name for name, code in ICONS.items()})
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({name: (UPEM, 0) for name in order})
    fb.setupHorizontalHeader(ascent=UPEM, descent=0)
    fb.setupNameTable({"familyName": "MarkbitIcons", "styleName": "Regular"})
    fb.setupOS2(sTypoAscender=UPEM, sTypoDescender=0, usWinAscent=UPEM, usWinDescent=0)
    fb.setupPost()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    fb.save(str(OUTPUT))
    print(f"wrote {OUTPUT} with {len(ICONS)} icon(s)")


if __name__ == "__main__":
    main()
