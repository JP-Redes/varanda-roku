"""Gera as fontes a partir das versões variáveis (requer fonttools).

  make_fonts.py figtree.ttf             as três do app
  make_fonts.py --titulo outfit.ttf     a do nome e dos títulos, em servidor/desktop
"""
import sys
from pathlib import Path
from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parent.parent
LATIN = [*range(0x20, 0x250), *range(0x2010, 0x2040), 0x20AC, 0x2122]


def cut(source, weight):
    font = instantiateVariableFont(TTFont(source), {"wght": weight})
    part = subset.Subsetter(subset.Options(layout_features=["kern"], name_IDs=["*"], glyph_names=True))
    part.populate(unicodes=LATIN)
    part.subset(font)
    return font


if sys.argv[1] == "--titulo":
    font = cut(sys.argv[2], 600)
    # O Windows acha a fonte pelo nome da família: o peso é um só, então ela se apresenta como a normal.
    names = {1: "Varanda Titulo", 2: "Regular", 3: "Varanda Titulo", 4: "Varanda Titulo", 6: "VarandaTitulo"}
    for entry in font["name"].names:
        if entry.nameID in names:
            entry.string = names[entry.nameID]
    font["name"].names = [entry for entry in font["name"].names if entry.nameID not in (16, 17, 21, 22, 25)]
    font["OS/2"].usWeightClass, font["OS/2"].fsSelection, font["head"].macStyle = 400, 64, 0
    font.save(ROOT / "servidor" / "desktop" / "titulo.ttf")
else:
    for name, weight in (("display.ttf", 760), ("text.ttf", 450), ("strong.ttf", 620)):
        cut(sys.argv[1], weight).save(ROOT / "app" / "fonts" / name)
