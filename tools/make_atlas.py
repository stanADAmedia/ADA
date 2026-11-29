"""Растеризует шрифты в атлас глифов assets/glyphs.atlas.

Атлас — это только данные (как файл шрифта). Раскладку текста и рисование
кадров делает программа на Аде (src/type_faces.adb).

Формат, little-endian:
  "ATL1", u16 число гарнитур
  на гарнитуру: u16 кегль, i16 подъём, u32 число глифов
  на глиф: u32 код, i32 ширина хода * 64, i16 dx, i16 dy (от базовой линии),
           u16 w, u16 h, w*h байт покрытия
Порядок гарнитур совпадает с типом Face в src/type_faces.ads.
"""
import struct, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FACES = [  # (файл, кегль) — Title, Body, Small, Display, Code, Meta
    ("Inter-Regular.otf", 30),
    ("Inter-Regular.otf", 22),
    ("Inter-Regular.otf", 19),
    ("InterDisplay-Regular.otf", 78),
    ("IBMPlexMono-Regular.ttf", 19),
    ("IBMPlexMono-Regular.ttf", 15),
]
CHARS = [chr(c) for c in range(32, 127)] + [chr(c) for c in range(0x410, 0x450)] \
    + list("Ёё₀₁₂₃₄₅₆₇₈₉ₙₖⁿˣᵏ⁰¹²³⁴⁵⁶⁷⁸⁹−→←·—–«»Σ∑●×≠≤≥…°′")

def cmap(path):
    from fontTools.ttLib import TTFont
    return TTFont(path).getBestCmap()

out = bytearray(b"ATL1") + struct.pack("<H", len(FACES))
for file, size in FACES:
    path = ROOT / "fonts" / file
    font = ImageFont.truetype(str(path), size)
    have = cmap(path)
    chars = [c for c in CHARS if ord(c) in have]
    ascent, _ = font.getmetrics()
    out += struct.pack("<hhI", size, ascent, len(chars))
    for ch in chars:
        adv = font.getlength(ch)
        x0, y0, x1, y1 = font.getbbox(ch, anchor="ls")
        w, h = max(0, x1 - x0), max(0, y1 - y0)
        data = b""
        if w and h:
            img = Image.new("L", (w, h), 0)
            ImageDraw.Draw(img).text((-x0, -y0), ch, font=font, anchor="ls", fill=255)
            data = img.tobytes()
        out += struct.pack("<IihhHH", ord(ch), round(adv * 64), x0, y0, w, h) + data
(ROOT / "assets" / "glyphs.atlas").write_bytes(out)
print(f"{len(out)} bytes")
