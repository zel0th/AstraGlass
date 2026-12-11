#!/usr/bin/env python3
"""Build a Unicode astrology font from the bundled OFL Astronomicon outlines.

Rebuild only: python3 -m pip install fonttools; python3 scripts/build-symbol-font.py
Normal app builds use the committed TTF and require no Python font dependency.
ASCII and a few mathematical fallbacks come from bundled DejaVu Sans.
"""
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.transformPen import TransformPen

ROOT = Path(__file__).resolve().parents[1] / 'Resources/Fonts'
astro = TTFont(ROOT / 'Astronomicon.ttf')
base = TTFont(ROOT / 'DejaVuSans.ttf')
mapping = {chr(n): chr(ord('A') + n - 0x2648) for n in range(0x2648, 0x2654)}
mapping.update(dict(zip('♁☉☽☿♀♂♃♄♅♆♇⯓⚷⚳⚴⚵⚶☊☋⚸⊗', '>QRSTUVWXY_Zqlmnogiz?')))
mapping.update({'☌':'!', '☍':'"', '□':'#', '△':'$', '✶':'%', '℞':'N'})
outlines = {}; metrics = {}; cmap = {}

def add(code, font, character):
    source = font.getBestCmap()[ord(character)]
    name = 'u%04X' % code
    glyphs = font.getGlyphSet()
    scale = 1000 / font['head'].unitsPerEm
    pen = TTGlyphPen(None)
    # Decompose composites through the source glyph set before transformation.
    from fontTools.pens.recordingPen import DecomposingRecordingPen
    recording = DecomposingRecordingPen(glyphs)
    glyphs[source].draw(recording)
    recording.replay(TransformPen(pen, (scale, 0, 0, scale, 0, 0)))
    outlines[name] = pen.glyph()
    advance, lsb = font['hmtx'][source]
    metrics[name] = (round(advance * scale), round(lsb * scale))
    cmap[code] = name

for char in ''.join(chr(i) for i in range(32,127)) + '∠°′−':
    add(ord(char), base, char)
for char, original in mapping.items():
    add(ord(char), astro, original)
# Original geometric glyphs. PUA assignments are internal to AstraGlass.
# Vertex is a V with a crossing; East Point is a rising sun on the horizon.
def polygon(pen, points):
    pen.moveTo(points[0])
    for point in points[1:]:
        pen.lineTo(point)
    pen.closePath()

def custom(code, contours):
    name = f'u{code:04X}'
    pen = TTGlyphPen(None)
    for path in contours:
        polygon(pen, path)
    outlines[name] = pen.glyph()
    metrics[name] = (820, min(x for path in contours for x, _ in path))
    cmap[code] = name

custom(0xE001, [
    [(78, 650), (155, 650), (411, 113), (667, 650), (744, 650), (449, 34), (373, 34)],
    [(150, 364), (672, 364), (672, 302), (150, 302)]
])
custom(0xE002, [
    [(62, 208), (758, 208), (758, 268), (62, 268)],
    [(170, 317), (170, 371), (196, 457), (254, 524), (328, 563), (410, 576),
     (492, 563), (566, 524), (624, 457), (650, 371), (650, 317),
     (585, 317), (585, 365), (567, 426), (527, 475), (473, 505), (410, 515),
     (347, 505), (293, 475), (253, 426), (235, 365), (235, 317)],
    [(376, 613), (444, 613), (444, 694), (376, 694)]
])
pen = TTGlyphPen(None); outlines['.notdef'] = pen.glyph(); metrics['.notdef'] = (600,0)
builder = FontBuilder(1000, isTTF=True)
builder.setupGlyphOrder(['.notdef'] + sorted(n for n in outlines if n != '.notdef'))
builder.setupCharacterMap(cmap); builder.setupGlyf(outlines); builder.setupHorizontalMetrics(metrics)
builder.setupHorizontalHeader(ascent=1100, descent=-300)
builder.setupNameTable({'familyName':'AstraGlass Astrology', 'styleName':'Regular',
    'uniqueFontIdentifier':'AstraGlassAstrology-1.0', 'fullName':'AstraGlass Astrology',
    'psName':'AstraGlassAstrology', 'version':'Version 1.0',
    'copyright':'Astronomicon outlines Copyright Roberto Corona, SIL OFL 1.1. ASCII from DejaVu Sans; see bundled licenses.',
    'licenseDescription':'SIL Open Font License 1.1; DejaVu/Bitstream notices also apply to ASCII outlines.'})
builder.setupOS2(sTypoAscender=1100, sTypoDescender=-300, usWinAscent=1100, usWinDescent=300)
builder.setupPost(); builder.setupMaxp()
# Keep regeneration deterministic on other computers.
builder.font['head'].created = astro['head'].created
builder.font['head'].modified = astro['head'].modified
builder.font.recalcTimestamp = False
builder.save(ROOT / 'AstraGlassAstrology.ttf')
print('AstraGlassAstrology.ttf:', len(cmap), 'glyphs; traditional Pluto U+2BD3 and Vertex/East Point symbols included')
