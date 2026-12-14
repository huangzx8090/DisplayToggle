"""python3 tools/keycaps.py /tmp/preview (Pillow, macOS)"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

out = Path(sys.argv[1])
out.mkdir(exist_ok=True)
image = Image.new("RGB", (2208, 880), "#17191f")
draw = ImageDraw.Draw(image)
keys = []
rows = [
    (["esc"] + [f"F{i}" for i in range(1,13)] + [""], [1]*14),
    (list("`1234567890-=") + ["delete"], [1]*13+[2]),
    (["tab"] + list("QWERTYUIOP[]") + [chr(92)], [1.5]+[1]*12+[1.5]),
    (["caps lock"] + list("ASDFGHJKL;'") + ["return"], [1.8]+[1]*11+[2.2]),
    (["shift"] + list("ZXCVBNM,./") + ["shift"], [2.3]+[1]*10+[2.7]),
    (["fn","control","option","command","","command","option","◀","▼","▶"],
     [1,1,1,1.3,5.4,1.3,1,1,1,1])
]


def key(x, y, w, h, label):
    keys.append([x, y, w, h])
    size = 40 if len(label) == 1 else 23
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Unicode.ttf", size)
    draw.text(((x+138)*8,(93-y)*8), label, font=font, anchor="mm", fill="#f0f3ff")


for row, (labels, widths) in enumerate(rows):
    pitch = 271 / sum(widths)
    x = -135.5
    for unit, label in zip(widths, labels, strict=True):
        center = x + pitch*unit/2
        y = 83 - row*18
        if label in ("◀", "▼", "▶"):
            key(center, y-4.3, pitch-1.7, 7.8, label)
            if label == "▼":
                key(center, y+4.3, pitch-1.7, 7.8, "▲")
        else:
            key(center, y, pitch*unit-1.7, 16.4, label)
        x += pitch*unit
image.save(out / "keys.png")
(out / "keys.json").write_text(json.dumps(keys))
