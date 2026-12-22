#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["fonttools"]
# ///
"""The status dot glyph: a monochrome circle at U+FF200, drawn over two cells and coloured by the renderer.

Its diameter is halfway between the separator dot (U+25CF, about 400 units per 1000 em) and the ring (1230), and it
shares the ring's centre height. Print it followed by one space. Without -i it writes the standalone font
"Statusline Dot"; with -i it adds the glyph to an existing TrueType font (the Windows Terminal ring font).
"""
import argparse

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

EM, ASC, DESC, NAME = 1000, 800, 200, "Statusline Dot"


def circle(cx, cy, r):
    """A filled circle from eight quadratic arcs."""
    pen = TTGlyphPen(None)
    d, c = round(r * 0.7071), round(r * 0.4142)
    pen.moveTo((cx, cy + r))
    pen.qCurveTo((cx + c, cy + r), (cx + d, cy + d))
    pen.qCurveTo((cx + r, cy + c), (cx + r, cy))
    pen.qCurveTo((cx + r, cy - c), (cx + d, cy - d))
    pen.qCurveTo((cx + c, cy - r), (cx, cy - r))
    pen.qCurveTo((cx - c, cy - r), (cx - d, cy - d))
    pen.qCurveTo((cx - r, cy - c), (cx - r, cy))
    pen.qCurveTo((cx - r, cy + c), (cx - d, cy + d))
    pen.qCurveTo((cx - c, cy + r), (cx, cy + r))
    pen.closePath()
    return pen.glyph()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-o", "--output", required=True, help="output .ttf path")
    ap.add_argument("-i", "--input", help="TrueType font to add the glyph to (default: a standalone font)")
    ap.add_argument("-d", "--diameter", type=int, default=815, help="units per 1000 em")
    ap.add_argument("-y", "--cy", type=int, default=386, help="centre height, units per 1000 em")
    ap.add_argument("-w", "--cell", type=int, default=545, help="cell width per 1000 em of the terminal font")
    ap.add_argument("-c", "--codepoint", type=lambda s: int(s, 16), default=0xFF200, help="hex code point")
    args = ap.parse_args()

    if args.input:
        font = TTFont(args.input)
        k = font["head"].unitsPerEm / EM
        glyph = circle(round(args.cell * k), round(args.cy * k), round(args.diameter * k / 2))
        glyph.recalcBounds(font["glyf"])
        name = "statusdot"
        if name not in font.getGlyphOrder():
            font.setGlyphOrder(font.getGlyphOrder() + [name])
        font["glyf"][name] = glyph
        font["hmtx"][name] = (round(args.cell * k), glyph.xMin)
        for table in font["cmap"].tables:
            if table.isUnicode() and table.format in (12, 13):
                table.cmap[args.codepoint] = name
        font.save(args.output)
        assert TTFont(args.output).getBestCmap()[args.codepoint] == name
        return

    glyph = circle(args.cell, args.cy, round(args.diameter / 2))
    fb = FontBuilder(EM, isTTF=True)
    fb.setupGlyphOrder([".notdef", "statusdot"])
    fb.setupCharacterMap({args.codepoint: "statusdot"})
    fb.setupGlyf({".notdef": TTGlyphPen(None).glyph(), "statusdot": glyph})
    fb.setupHorizontalMetrics({".notdef": (args.cell, 0), "statusdot": (args.cell, args.cell - round(args.diameter / 2))})
    fb.setupHorizontalHeader(ascent=ASC, descent=-DESC)
    fb.setupNameTable({"familyName": NAME, "styleName": "Regular", "psName": NAME.replace(" ", "") + "-Regular"})
    fb.setupOS2(sTypoAscender=ASC, sTypoDescender=-DESC, usWinAscent=ASC, usWinDescent=DESC)
    fb.setupPost()
    fb.save(args.output)


if __name__ == "__main__":
    main()
