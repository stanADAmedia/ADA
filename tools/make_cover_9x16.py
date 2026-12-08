"""Vertical 9:16 cover: the finished cloth with the aircraft flying over it.

The cloth is drawn by the Ada program at exact thread size:
    ./bin/weave cloth 2.6 | ffmpeg -f rawvideo -pix_fmt rgb24 -s 1920x1080 -i - \
        -vf crop=936:936:492:72 cloth936.png
The aircraft repeats the geometry of Draw_Plane in src/loom.adb
(coral fuselage, swept wings, tail, the comb-wing with twenty teeth).

    python3 tools/make_cover_9x16.py cloth936.png press/cover_9x16.png
"""
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
W, H = 1080, 1920
PAPER = (236, 232, 226)
INK = (28, 27, 25)
SMOKE = (108, 103, 95)
QUIET = (142, 136, 127)
CORAL = (240, 80, 59)

cloth = Image.open(sys.argv[1]).convert("RGB")
CW = cloth.width                       # 936: 360 threads x 2.6 px
CX0, CY0 = (W - CW) // 2, 560          # cloth placement
AXIS_X = CX0 + CW / 2                  # the coral track thread

page = Image.new("RGB", (W, H), PAPER)
page.paste(cloth, (CX0, CY0))
d = ImageDraw.Draw(page)
d.rectangle([CX0 - 1, CY0 - 1, CX0 + CW, CY0 + CW], outline=(207, 201, 192))

# The track thread runs on past the cloth towards the aircraft, as a hairline.
for y in range(CY0 - 80, CY0, 6):
    d.line([(AXIS_X, y), (AXIS_X, y + 3)], fill=CORAL, width=2)

# Aircraft, drawn 4x and reduced for smooth edges.
SS = 4
PX, PY = AXIS_X, CY0 + 330             # centre: over the upper part of the cloth
SPAN = 255                             # half span, px
BANK = -9.0                            # degrees, a gentle left bank
DX, DY = math.sin(math.radians(BANK)), -math.cos(math.radians(BANK))   # nose
NX, NY = -DY, DX                                                        # right wing


def plane_layer(colour_body, colour_comb, colour_teeth, struck):
    img = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
    g = ImageDraw.Draw(img)

    def stroke(x0, y0, x1, y1, r, c):
        p0 = (x0 * SS, y0 * SS)
        p1 = (x1 * SS, y1 * SS)
        g.line([p0, p1], fill=c, width=int(2 * r * SS))
        for (x, y) in (p0, p1):
            g.ellipse([x - r * SS, y - r * SS, x + r * SS, y + r * SS], fill=c)

    def at(a, b):            # a along the nose, b along the right wing
        return PX + DX * a + NX * b, PY + DY * a + NY * b

    # Comb-wing across the score lanes, with its twenty teeth.
    stroke(*at(0, -SPAN), *at(0, SPAN), 3.2, colour_comb)
    lane = SPAN * 2 / 22
    for k in range(20):
        b = -SPAN + lane * (k + 1.5)
        c = colour_teeth[1] if k in struck else colour_teeth[0]
        stroke(*at(-14, b), *at(16 if k in struck else 12, b), 2.6 if k in struck else 2.0, c)
    # Fuselage, nose, swept wings, tail.
    stroke(*at(-0.95 * SPAN, 0), *at(0.9 * SPAN, 0), 11, colour_body)
    stroke(*at(0.9 * SPAN, 0), *at(0.98 * SPAN, 0), 8, colour_body)
    for k in (-1, 1):
        stroke(*at(0.2 * SPAN, 0), *at(-0.3 * SPAN, k * (SPAN - 6)), 7, colour_body)
        stroke(*at(-0.78 * SPAN, 0), *at(-0.95 * SPAN, k * 0.36 * SPAN), 5.5, colour_body)
    return img.resize((W, H), Image.LANCZOS)


struck = {3, 8, 9, 14, 17}
# Shadow on the cloth: the same silhouette, offset and blurred — the aircraft is above it.
shadow = plane_layer((20, 18, 16, 255), (20, 18, 16, 255), ((20, 18, 16, 255),) * 2, struck)
shadow = shadow.filter(ImageFilter.GaussianBlur(14))
alpha = shadow.split()[3].point(lambda a: int(a * 0.42))
shadow.putalpha(alpha)
page.paste(shadow, (64, 104), shadow)

# Construction ring around the aircraft, as in the video.
ring = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))
rg = ImageDraw.Draw(ring)
R = (SPAN + 40) * SS
rg.ellipse([PX * SS - R, PY * SS - R, PX * SS + R, PY * SS + R], outline=CORAL + (150,), width=2 * SS)
ring = ring.resize((W, H), Image.LANCZOS)
page.paste(ring, (0, 0), ring)

plane = plane_layer(CORAL + (255,), INK + (255,), (QUIET + (255,), CORAL + (255,)), struck)
page.paste(plane, (0, 0), plane)

# Type.
inter = str(ROOT / "fonts" / "Inter-Regular.otf")
display = str(ROOT / "fonts" / "InterDisplay-Regular.otf")
mono = str(ROOT / "fonts" / "IBMPlexMono-Regular.ttf")
d = ImageDraw.Draw(page)


def text(xy, s, font, size, fill, tracking=0.0):
    f = ImageFont.truetype(font, size)
    x, y = xy
    for ch in s:
        d.text((x, y), ch, font=f, fill=fill)
        x += f.getlength(ch) + tracking


text((72, 96), "ЖАККАРДОВЫЙ СТАНОК НА ЯЗЫКЕ АДА", mono, 24, SMOKE, 2.0)
text((66, 150), "Станок", display, 128, INK, -3)
text((66, 284), "Ады Лавлейс", display, 128, INK, -3)
d.rectangle([72, 448, 232, 453], fill=CORAL)

text((72, CY0 + CW + 60), "Числа Бернулли ×", inter, 44, INK)
text((72, CY0 + CW + 116), "взлёт рейса Москва — Казань", inter, 44, INK)
text((72, CY0 + CW + 210), "«Аналитическая машина ткёт алгебраические узоры,", inter, 27, SMOKE)
text((72, CY0 + CW + 248), "как жаккардовый станок ткёт цветы и листья».", inter, 27, SMOKE)
text((72, CY0 + CW + 300), "АДА ЛАВЛЕЙС, «ПРИМЕЧАНИЕ A», 1843", mono, 21, QUIET, 1.6)

page.save(sys.argv[2])
print("saved", sys.argv[2], page.size)
