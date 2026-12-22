#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["fonttools"]
# ///
"""Two-tone ring font for Windows Terminal: Lab5's outlines as colour glyphs with the colours baked in.

Windows Terminal recolours the part of a glyph that reaches into the next cell, so the two overlapping Lab5 glyphs
lose their two tones there. It draws the layers of a COLR version 0 glyph in their own palette colours and applies
no text colour, so one glyph per percentage carries both the grey track and the heat colour.

  base_f + p   fill:  grey remainder, arc 0..p in the heat colour of p
  base_d + u   drain: arc 0..u in grey, remainder in the heat colour of u  (u = percent used)

Each glyph advances one cell and is drawn over two: print it followed by one space.
"""
import argparse

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

GREY = (76, 76, 76)


def heat(p):
    """The renderers' three-stop heat ramp, with their integer arithmetic."""
    if p <= 50:
        return (40 + 180 * p // 50, 170 - 10 * p // 50, 60 - 60 * p // 50)
    q = p - 50
    return (220 - 40 * q // 50, 160 - 160 * q // 50, 0)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-i", "--input", required=True, help="Lab5 .ttf holding the outlines")
    ap.add_argument("-o", "--output", required=True, help="output .ttf path")
    ap.add_argument("-n", "--name", default="Statusline Rings Win", help="family name")
    ap.add_argument("-f", "--base-fill", type=lambda s: int(s, 16), default=0xFF100, help="hex base, fill glyphs")
    ap.add_argument("-d", "--base-drain", type=lambda s: int(s, 16), default=0xFF180, help="hex base, drain glyphs")
    ap.add_argument("-w", "--cell", type=int, default=545, help="cell width per 1000 em of the terminal font")
    args = ap.parse_args()

    src = TTFont(args.input)
    outlines, src_cmap = src.getGlyphSet(), src.getBestCmap()
    width = args.cell                                            # Lab5 puts its second glyph this far to the right

    def outline(cp, dx):
        pen = TTGlyphPen(None)
        outlines[src_cmap[cp]].draw(TransformPen(pen, (1, 0, 0, 1, dx, 0)))
        return pen.glyph()

    names, glyphs, cmap, layers = [".notdef"], {".notdef": TTGlyphPen(None).glyph()}, {}, {}
    for p in range(101):
        names += [f"rem{p:03d}", f"arc{p:03d}"]
        glyphs[f"rem{p:03d}"] = outline(0xFF000 + p, 0)
        glyphs[f"arc{p:03d}"] = outline(0xFF080 + p, width)      # drawn from the second cell in Lab5
    for p in range(101):
        for kind, base, rem_colour, arc_colour in (("fill", args.base_fill, 0, p + 1), ("drain", args.base_drain, p + 1, 0)):
            name = f"{kind}{p:03d}"
            names.append(name)
            glyphs[name] = glyphs["rem000"]                      # full ring where colour layers are ignored
            cmap[base + p] = name
            layers[name] = [(layer, colour) for layer, colour in ((f"rem{p:03d}", rem_colour), (f"arc{p:03d}", arc_colour))
                            if glyphs[layer].numberOfContours]

    fb = FontBuilder(src["head"].unitsPerEm, isTTF=True)
    fb.setupGlyphOrder(names)
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({n: (width, glyphs[n].xMin if glyphs[n].numberOfContours else 0) for n in names})
    hhea = src["hhea"]
    fb.setupHorizontalHeader(ascent=hhea.ascent, descent=hhea.descent)
    fb.setupNameTable({"familyName": args.name, "styleName": "Regular", "psName": args.name.replace(" ", "") + "-Regular"})
    fb.setupOS2(sTypoAscender=hhea.ascent, sTypoDescender=hhea.descent, usWinAscent=hhea.ascent, usWinDescent=-hhea.descent)
    fb.setupPost()
    fb.setupCOLR(layers, version=0)
    fb.setupCPAL([[tuple(c / 255 for c in (*rgb, 255)) for rgb in (GREY, *map(heat, range(101)))]])
    fb.save(args.output)


if __name__ == "__main__":
    main()
