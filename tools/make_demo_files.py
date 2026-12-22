"""Draws the demo's Aseprite files: a knight (indexed colour, tags, a hidden hat layer, a multiply shadow, slices) and a
9-slice window panel. Our own art, made by code.

    python tools/make_demo_files.py
"""
import math, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asefile import Sprite, Tag, Slice, UserData, read, render, to_png

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "source", "GMAseprite_gml", "datafiles", "demo")

PALETTE = [(0, 0, 0, 0), (34, 28, 46, 255, "outline"), (242, 196, 156, 255, "skin"), (204, 146, 112, 255, "skin shade"),
           (198, 208, 222, 255, "armour light"), (134, 146, 168, 255, "armour"), (82, 90, 114, 255, "armour dark"),
           (206, 48, 66, 255, "cape"), (138, 24, 44, 255, "cape dark"), (236, 240, 248, 255, "blade"), (156, 104, 44, 255, "hilt"),
           (24, 22, 34, 255, "eye"), (62, 146, 84, 255, "hat"), (234, 202, 64, 255, "hat band"), (70, 66, 96, 255, "shadow"),
           (96, 62, 42, 255, "hair")]


class Grid:
    def __init__(self, w=32, h=32):
        self.w, self.h = w, h
        self.p = [0] * (w * h)

    def put(self, x, y, c):
        x, y = int(round(x)), int(round(y))
        if 0 <= x < self.w and 0 <= y < self.h:
            self.p[y * self.w + x] = c

    def rect(self, x0, y0, x1, y1, c, outline=None):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                edge = x in (x0, x1) or y in (y0, y1)
                self.put(x, y, outline if (outline and edge) else c)

    def ellipse(self, cx, cy, rx, ry, c, outline=None):
        for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
            for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
                d = ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2
                if d <= 1:
                    inner = ((x - cx) / max(rx - 1, 0.5)) ** 2 + ((y - cy) / max(ry - 1, 0.5)) ** 2
                    self.put(x, y, outline if (outline and inner > 1) else c)

    def line(self, x0, y0, x1, y1, c, width=1):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
        for i in range(n + 1):
            t = i / n
            x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            for dx in range(width):
                self.put(x + dx * 0.5, y, c)

    def bytes(self):
        return bytes(self.p)


# 16 frames: idle 0-3, walk 4-9, attack 10-13, hurt 14-15
BOB = [0, 0, 1, 1, 0, -1, 0, 0, -1, 0, 0, 0, 1, 1, 0, 0]
SWORD = [100, 100, 104, 104, 95, 100, 105, 95, 100, 105, -70, -25, 35, 75, 120, 125]


def hero_layers(f):
    dy = BOB[f]
    dx = -1 if f >= 14 else 0
    walk = f - 4 if 4 <= f <= 9 else None
    shadow, cape, body, armour, sword, hat = (Grid() for _ in range(6))
    shadow.ellipse(16, 29.5, 8 - (1 if dy < 0 else 0), 2, 14)
    # cape swings behind
    sway = [0, 0, 1, 1, 1, 2, 1, 0, -1, 0, 2, 2, 1, 0, -1, -1][f]
    for y in range(15, 26):
        k = (y - 15) / 10
        cape.rect(int(10 - sway * k) + dx, y + dy, int(19 - sway * k) + dx, y + dy, 7 if y < 24 else 8)
    # legs
    if walk is not None:
        ph = [(0, 0), (-1, -1), (-2, 0), (0, 0), (1, -1), (2, 0)][walk]
        lx, ly_, rx, ry = 12 + ph[0], 23 + ph[1], 17 - ph[0], 23 + (-1 if ph[1] == 0 and walk in (2, 5) else 0)
    else:
        lx, ly_, rx, ry = 12, 23, 17, 23
    body.rect(lx + dx, ly_ + dy, lx + 3 + dx, 28 + min(0, dy), 6, 1)
    body.rect(rx + dx, ry + dy, rx + 3 + dx, 28 + min(0, dy), 6, 1)
    # head
    body.ellipse(16 + dx, 10 + dy, 5.5, 5.5, 2, 1)
    body.rect(12 + dx, 5 + dy, 20 + dx, 7 + dy, 15)
    body.put(18 + dx, 10 + dy, 11)
    body.put(19 + dx, 10 + dy, 11)
    body.rect(13 + dx, 12 + dy, 14 + dx, 12 + dy, 3)
    # armour on the body
    armour.rect(11 + dx, 15 + dy, 21 + dx, 23 + dy, 5, 1)
    armour.rect(13 + dx, 16 + dy, 15 + dx, 18 + dy, 4)
    armour.rect(11 + dx, 21 + dy, 21 + dx, 21 + dy, 6)
    # the sword from the hand
    hx, hy = 21 + dx, 19 + dy
    a = math.radians(SWORD[f])
    sword.line(hx, hy, hx + math.cos(a) * 3, hy + math.sin(a) * 3, 10, 2)
    sword.line(hx + math.cos(a) * 3, hy + math.sin(a) * 3, hx + math.cos(a) * 11, hy + math.sin(a) * 11, 9, 2)
    sword.ellipse(hx, hy, 1.6, 1.6, 2, 1)
    # a hat, hidden in the file (the demo shows it with the option "show")
    hat.rect(10 + dx, 5 + dy, 22 + dx, 6 + dy, 12, 1)
    hat.rect(13 + dx, 1 + dy, 19 + dx, 5 + dy, 12, 1)
    hat.rect(13 + dx, 4 + dy, 19 + dx, 4 + dy, 13)
    return [shadow, cape, body, armour, sword, hat]


def hero():
    durations = [220, 160, 220, 160] + [90] * 6 + [60, 60, 90, 200] + [80, 120]
    s = Sprite(32, 32, depth=8, durations=durations, palette=PALETTE, transparent=0)
    s.add_layer("Shadow", blend=1, opacity=140)
    s.add_layer("Cape")
    s.add_layer("Body")
    s.add_layer("Armour")
    s.add_layer("Sword")
    s.add_layer("Hat", visible=False, user_data=UserData(text="Shown by the demo's H key"))
    for f in range(16):
        for li, g in enumerate(hero_layers(f)):
            if any(g.p):
                s.add_cel(li, f, 0, 0, 32, 32, g.bytes())
    s.tags = [Tag("idle", 0, 3, 2, 0, (120, 200, 120)),
              Tag("walk", 4, 9, 0, 0, (120, 160, 240)),
              Tag("attack", 10, 13, 0, 1, (240, 120, 100), UserData(color=(240, 120, 100, 255), props={0: {"damage": (6, 3), "sound": (13, "swish")}})),
              Tag("hurt", 14, 15, 1, 2, (250, 220, 80))]
    s.slices = [Slice("feet", [(0, 0, 0, 32, 32, None, (16, 30))]),
                Slice("hitbox", [(0, 10, 4, 12, 25, None, None), (10, 20, 4, 11, 14, None, None), (12, 20, 14, 11, 12, None, None),
                                 (14, 9, 4, 12, 25, None, None)], UserData(color=(255, 60, 60, 255)))]
    return s


def panel():
    s = Sprite(24, 24, durations=[100])
    s.add_layer("Frame")
    s.add_layer("Shine", blend=2, opacity=90)

    def px(x, y):
        edge = min(x, y, 23 - x, 23 - y)
        if edge == 0: return (34, 28, 46, 255) if (x, y) not in ((0, 0), (0, 23), (23, 0), (23, 23)) else (0, 0, 0, 0)
        if edge == 1: return (236, 196, 92, 255)
        if edge == 2: return (176, 128, 52, 255)
        if edge <= 7:
            corner = (x < 8 or x > 15) and (y < 8 or y > 15)
            return (64, 84, 150, 255) if not corner or (x + y) % 2 else (54, 72, 132, 255)
        return (40, 52, 98, 235)
    s.add_cel(0, 0, 0, 0, 24, 24, b"".join(bytes(px(x, y)) for y in range(24) for x in range(24)))
    s.add_cel(1, 0, 3, 3, 18, 4, b"".join(bytes((255, 255, 255, 120 if y < 2 else 60)) for y in range(4) for x in range(18)))
    s.slices = [Slice("window", [(0, 0, 0, 24, 24, (8, 8, 8, 8), None)])]
    return s


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, s in (("hero", hero()), ("panel", panel())):
        path = os.path.join(OUT, name + ".aseprite")
        s.save(path)
        r = read(open(path, "rb").read())
        out = os.path.join(ROOT, "tools", "out", "demo_png")
        os.makedirs(out, exist_ok=True)
        from PIL import Image
        sheet = Image.new("RGBA", (r["w"] * len(r["frames"]), r["h"]))
        for f in range(len(r["frames"])):
            to_png(render(r, f), r["w"], r["h"], os.path.join(out, "%s_%d.png" % (name, f)))
            sheet.paste(Image.open(os.path.join(out, "%s_%d.png" % (name, f))), (f * r["w"], 0))
        sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST).save(os.path.join(out, name + "_sheet.png"))
        print(name, os.path.getsize(path), "bytes")


if __name__ == "__main__":
    main()
