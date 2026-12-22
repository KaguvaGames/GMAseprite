"""Makes GMAseprite's test files: .aseprite files that cover every part of the format, the pictures our Python renderer
draws from them, and expect.json with what the game must read from each file.

    python tools/make_test_files.py

Writes source/GMAseprite_gml/datafiles/test/. tools/aseprite_refs.py later checks the pictures against Aseprite's own.
"""
import json, os, random, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asefile import Sprite, Tag, Slice, Tileset, UserData, read, render, to_png, BLEND

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "source", "GMAseprite_gml", "datafiles", "test")


def rgba(w, h, f):
    return b"".join(bytes(f(x, y)) for y in range(h) for x in range(w))


def disc(cx, cy, r, col, edge=None):
    def f(x, y):
        d = ((x - cx) ** 2 + (y - cy) ** 2) ** 0.5
        if d <= r - 1: return col
        if d <= r: return edge or (col[0], col[1], col[2], col[3] // 2)
        return (0, 0, 0, 0)
    return f


def files():
    rnd = random.Random(7)
    out = {}

    # 1. basic: frames with their own times, cel places (some off the canvas), cel and layer opacity, a hidden layer,
    #    a reference layer, a linked cel, precise bounds (cel extra), a raw cel
    s = Sprite(32, 24, durations=[100, 150, 80, 200])
    s.add_layer("Back")
    s.add_layer("Body", opacity=200)
    s.add_layer("Hidden", visible=False)
    s.add_layer("Ref", reference=True)
    s.add_layer("Top")
    s.add_cel(0, 0, 0, 0, 32, 24, rgba(32, 24, lambda x, y: (40 + x * 5, 60 + y * 6, 120, 255 if y < 18 else 140)))
    for f in range(3):
        s.add_cel(1, f, -4 + f * 9, 3 + f * 2, 14, 14, rgba(14, 14, disc(7, 7, 6.5, (230, 80 + f * 60, 30, 255))), opacity=255 if f != 2 else 180,
                  extra=(-4 + f * 9, 3 + f * 2, 14, 14) if f == 1 else None)
    s.add_cel(1, 3, kind="link", link=1)
    s.add_cel(2, 0, 0, 0, 32, 24, rgba(32, 24, lambda x, y: (255, 0, 255, 255)))
    s.add_cel(3, 1, 0, 0, 32, 24, rgba(32, 24, lambda x, y: (0, 255, 0, 255)))
    s.add_cel(4, 2, 20, 12, 16, 16, rgba(16, 16, lambda x, y: (255, 255, 255, (x * 16) % 256)), kind="raw")
    out["basic"] = s

    # 2. every blend mode, one per frame, over a backdrop whose alpha goes from 0 to 255 and back
    n = len(BLEND)
    s = Sprite(32, 32, frames=n)
    s.add_layer("Back")
    s.add_cel(0, 0, 0, 0, 32, 32, rgba(32, 32, lambda x, y: (x * 8, y * 8, (x * y) % 256, 0 if x < 4 else min(255, (x - 4) * 12 + (y % 5) * 20))))
    for f in range(1, n):
        s.add_cel(0, f, kind="link", link=0)
    for i in range(n):
        li = s.add_layer("mode_" + BLEND[i], blend=i, opacity=230)
        s.add_cel(li, i, 2, 3, 28, 26, rgba(28, 26, lambda x, y: (255 - x * 9, (y * 10 + 40) % 256, (x * 5 + y * 3) % 256,
                                                             0 if y > 23 else min(255, 60 + y * 9 + (x % 3) * 15))), opacity=220)
    out["blend_modes"] = s

    # 3. the same over a fully opaque backdrop and with noise, so every channel value is tried
    s = Sprite(24, 24, frames=n)
    s.add_layer("Back")
    s.add_cel(0, 0, 0, 0, 24, 24, rgba(24, 24, lambda x, y: (rnd.randrange(256), rnd.randrange(256), rnd.randrange(256), 255)))
    for f in range(1, n):
        s.add_cel(0, f, kind="link", link=0)
    for i in range(n):
        li = s.add_layer("noise_" + BLEND[i], blend=i, opacity=255 if i % 2 else 128)
        s.add_cel(li, i, 0, 0, 24, 24, rgba(24, 24, lambda x, y: (rnd.randrange(256), rnd.randrange(256), rnd.randrange(256), rnd.choice((0, 255, rnd.randrange(256))))))
    out["blend_noise"] = s

    # 4. groups, nested and hidden; group opacity and blend mode are ignored (file flag 2 off)
    s = Sprite(32, 32, frames=2)
    li = [s.add_layer("Ground"),
          s.add_layer("Group A", kind=1, level=0, opacity=90, blend=1),
          s.add_layer("a1", level=1, blend=1),
          s.add_layer("Group B (hidden)", kind=1, level=1, visible=False),
          s.add_layer("b1", level=2),
          s.add_layer("a2", level=1, opacity=170),
          s.add_layer("Group C", kind=1, level=0),
          s.add_layer("c1 (hidden)", level=1, visible=False),
          s.add_layer("c2", level=1, blend=2)]
    s.add_cel(0, 0, 0, 0, 32, 32, rgba(32, 32, lambda x, y: (200, 180 - y * 3, 60 + x * 4, 255)))
    s.add_cel(0, 1, kind="link", link=0)
    for f in range(2):
        s.add_cel(2, f, 4 + f * 4, 4, 18, 18, rgba(18, 18, disc(9, 9, 8.6, (90, 140, 255, 220))))
        s.add_cel(4, f, 0, 0, 32, 32, rgba(32, 32, lambda x, y: (255, 0, 0, 255)))
        s.add_cel(5, f, 12, 10 + f * 3, 16, 16, rgba(16, 16, lambda x, y: (40, 230, 90, 255 if (x + y) % 4 else 120)))
        s.add_cel(7, f, 0, 0, 32, 32, rgba(32, 32, lambda x, y: (0, 0, 255, 255)))
        s.add_cel(8, f, 16, 0, 16, 32, rgba(16, 32, lambda x, y: (120, 60, 200, 160)))
    out["groups"] = s

    # 5. composed groups (file flag 2): each group is drawn on its own, then laid down with its opacity and blend mode
    s = Sprite(32, 32, frames=2, flags=3)
    s.add_layer("Ground")
    s.add_layer("Group A", kind=1, level=0, opacity=150, blend=2)
    s.add_layer("a1", level=1)
    s.add_layer("Inner", kind=1, level=1, blend=10, opacity=255)
    s.add_layer("i1", level=2)
    s.add_layer("a2", level=1, blend=1, opacity=200)
    s.add_cel(0, 0, 0, 0, 32, 32, rgba(32, 32, lambda x, y: (x * 8, 100, 255 - y * 8, 255 if x < 28 else 100)))
    s.add_cel(0, 1, kind="link", link=0)
    for f in range(2):
        s.add_cel(2, f, 2, 2, 20, 20, rgba(20, 20, disc(10, 10, 9.6, (250, 200, 40, 255))))
        s.add_cel(4, f, 8 + f * 6, 8, 16, 16, rgba(16, 16, lambda x, y: (200, 30, 160, 200)))
        s.add_cel(5, f, 0, 20, 32, 12, rgba(32, 12, lambda x, y: (60, 255 - x * 6, 120, 255)))
    out["groups_composed"] = s

    # 6. indexed colour: transparent index 5, a background layer, names and alpha in the palette, a palette change in frame 2
    pal = [(i * 8 % 256, (i * 37) % 256, (255 - i * 8) % 256, 255) for i in range(32)]
    pal[3] = (250, 250, 20, 128, "half yellow")
    pal[7] = (0, 0, 0, 0)
    pal[1] = pal[1] + ("ink",)
    s = Sprite(24, 20, depth=8, frames=3, transparent=5, palette=pal)
    s.add_layer("Background", background=True)
    s.add_layer("Sprite")
    s.add_layer("Shade", blend=1, opacity=160)
    s.add_cel(0, 0, 0, 0, 24, 20, bytes(5 if (x + y) % 7 == 0 else (x // 3 + y) % 32 for y in range(20) for x in range(24)))
    s.add_cel(0, 1, kind="link", link=0)
    s.add_cel(0, 2, kind="link", link=0)
    for f in range(3):
        s.add_cel(1, f, 3 + f * 3, 2, 12, 12, bytes(5 if (x - 6) ** 2 + (y - 6) ** 2 > 30 else (8 + (x + y) % 6 if f else 3) for y in range(12) for x in range(12)))
        s.add_cel(2, f, 0, 10, 24, 10, bytes((y * 4 + x) % 32 for y in range(10) for x in range(24)))
    s.palette_changes[2] = (8, [(255, 0, 0, 255), (0, 255, 0, 255), (0, 0, 255, 200), (255, 255, 255, 255)])
    out["indexed"] = s

    # 7. indexed colour with the old palette chunks (0x0004 and 0x0011) and no background layer
    for kind, name in ((4, "indexed_old4"), (0x11, "indexed_old11")):
        pal = [((i * 53) % 256, (i * 91) % 256, (i * 17) % 256) for i in range(16)]
        s = Sprite(16, 16, depth=8, frames=1, transparent=0, palette=pal, old_palette=kind)
        s.add_layer("Pixels")
        s.add_cel(0, 0, 0, 0, 16, 16, bytes((x ^ y) % 16 for y in range(16) for x in range(16)))
        out[name] = s

    # 8. greyscale: value and alpha, a screen layer
    s = Sprite(20, 20, depth=16, frames=2)
    s.add_layer("Grey")
    s.add_layer("Light", blend=2, opacity=200)
    for f in range(2):
        s.add_cel(0, f, 0, 0, 20, 20, b"".join(bytes(((x * 12 + f * 30) % 256, 255 if y < 14 else y * 10)) for y in range(20) for x in range(20)))
        s.add_cel(1, f, 5, 5, 10, 10, b"".join(bytes((200, 0 if (x + y) % 5 == 0 else 180)) for y in range(10) for x in range(10)))
    out["gray"] = s

    # 9. tags in every direction, with repeats, colours and user data; overlapping tags
    s = Sprite(16, 16, durations=[100, 100, 120, 80, 100, 100, 100, 50, 60, 70, 80, 300])
    s.add_layer("Frame")
    for f in range(12):
        s.add_cel(0, f, 0, 0, 16, 16, rgba(16, 16, lambda x, y: (f * 20, 255 - f * 20, 128, 255) if y < 4 + f else (0, 0, 0, 0)))
    s.tags = [Tag("walk", 0, 3, 0, 0, (255, 0, 0), UserData(text="steps", color=(255, 0, 0, 255), props={0: {"speed": (6, 3)}})),
              Tag("back", 4, 6, 1, 2, (0, 255, 0)),
              Tag("pong", 7, 10, 2, 3, (0, 0, 255)),
              Tag("gnop", 7, 10, 3, 0, (255, 255, 0)),
              Tag("once", 11, 11, 0, 1, (0, 255, 255)),
              Tag("all", 0, 11, 0, 0, (128, 128, 128)),
              Tag("pong1", 0, 2, 2, 1, (10, 20, 30)),
              Tag("pong0", 4, 6, 2, 0, (10, 20, 30)),
              Tag("back0", 0, 2, 1, 0, (10, 20, 30))]
    out["tags"] = s

    # 10. slices: a 9-slice panel with a pivot, keys that change, a key that hides the slice, user data
    s = Sprite(48, 32, frames=3)
    s.add_layer("Panel")
    def panel(x, y):
        edge = x < 6 or y < 6 or x >= 42 or y >= 26
        if (x < 2 or x > 45) and (y < 2 or y > 29): return (0, 0, 0, 0)
        return (90, 60, 30, 255) if edge else (220, 200, 150, 255) if (x + y) % 8 else (200, 180, 130, 255)
    for f in range(3):
        s.add_cel(0, f, 0, 0, 48, 32, rgba(48, 32, panel))
    s.slices = [Slice("panel", [(0, 0, 0, 48, 32, (6, 6, 36, 20), (24, 31)), (2, 2, 1, 44, 30, (5, 5, 34, 20), (22, 29))],
                      UserData(text="window", color=(10, 200, 30, 255), props={0: {"stretch": (1, True)}})),
                Slice("hit", [(0, 10, 8, 12, 14, None, None), (1, 0, 0, 0, 0, None, None), (2, 11, 8, 12, 15, None, None)]),
                Slice("feet", [(0, 20, 28, 1, 1, None, (0, 0))])]
    out["slices"] = s

    # 11. user data everywhere, properties of every type, layers with UUIDs (flag 4), properties of an extension
    s = Sprite(8, 8, flags=1 | 4, user_data=UserData(text="sprite text", color=(1, 2, 3, 4)))
    s.external = [(1, 2, "kaguva/test")]
    s.add_layer("Plain", user_data=UserData(text="layer note \u00e9\u4e2d", color=(200, 100, 50, 255)))
    props = {
        "bool": (1, True), "i8": (2, -100), "u8": (3, 200), "i16": (4, -30000), "u16": (5, 60000), "i32": (6, -2000000000),
        "u32": (7, 4000000000), "i64": (8, -(2 ** 60) - 3), "u64": (9, 2 ** 60 + 1), "small64": (8, 123456789012),
        "fixed": (10, -1.25), "float": (11, 0.5), "double": (12, 3.141592653589793), "string": (13, "h\u00e9llo"),
        "point": (14, (-3, 4)), "size": (15, (10, 20)), "rect": (16, (1, 2, 3, 4)),
        "vector": (17, (6, [1, 2, 3])), "mixed": (17, (0, [(13, "a"), (1, False), (12, 2.5)])),
        "map": (18, {"inner": (6, 7), "deeper": (18, {"x": (13, "y")})}),
        "uuid": (19, list(range(16)))}
    s.add_cel(0, 0, 0, 0, 8, 8, rgba(8, 8, lambda x, y: (x * 30, y * 30, 0, 255)),
              user_data=UserData(text="cel", props={0: props, 1: {"from_extension": (13, "yes")}}))
    out["userdata"] = s

    # 12. z-index: cels that move in front of or behind other layers, per frame
    s = Sprite(24, 24, frames=4)
    for i, col in enumerate([(255, 0, 0, 255), (0, 255, 0, 255), (0, 0, 255, 255)]):
        s.add_layer("L%d" % i)
        for f in range(4):
            z = [[0, 0, 0], [2, 0, 0], [0, 0, -2], [1, -1, 0]][f][i]
            s.add_cel(i, f, 2 + i * 5, 2 + i * 5, 12, 12, rgba(12, 12, lambda x, y, c=col: c), zindex=z)
    out["zindex"] = s

    # 13. a tilemap layer with every flip, over a normal layer
    def tile(k):
        return rgba(8, 8, lambda x, y: (0, 0, 0, 0) if k == 0 else ((k * 50) % 256, x * 30, y * 30, 255 if x != y else 120))
    s = Sprite(32, 32, frames=2, grid=(0, 0, 8, 8))
    s.tilesets = [Tileset(0, 8, 8, [tile(k) for k in range(5)], name="ground", tile_user_data=[None, UserData(text="tile 1")])]
    s.add_layer("Sky")
    s.add_layer("Tiles", kind=2, tileset=0, opacity=230)
    s.add_cel(0, 0, 0, 0, 32, 32, rgba(32, 32, lambda x, y: (100, 150, 255, 255)))
    s.add_cel(0, 1, kind="link", link=0)
    flips = [0, 0x80000000, 0x40000000, 0x20000000, 0xC0000000, 0xA0000000, 0x60000000, 0xE0000000]
    tiles = [((i * 3) % 5) | flips[i % 8] for i in range(16)]
    s.add_cel(1, 0, 0, 0, 4, 4, kind="tilemap", tiles=tiles)
    s.add_cel(1, 1, 4, -3, 3, 3, kind="tilemap", tiles=tiles[:9])
    out["tilemap"] = s

    # 14. an old file: frame times 0 (so the header's speed counts), no colour profile, raw cels
    s = Sprite(12, 12, frames=2, speed=120, profile=None)
    s.zero_frame_durations = True
    s.add_layer("Old")
    for f in range(2):
        s.add_cel(0, f, f, 0, 10, 10, rgba(10, 10, lambda x, y: (x * 25, f * 200, y * 25, 255)), kind="raw")
    out["old"] = s

    # 15. bigger, for the time it takes
    s = Sprite(128, 128, frames=8)
    for i in range(6):
        s.add_layer("big%d" % i, blend=[0, 0, 1, 2, 3, 0][i], opacity=[255, 255, 200, 255, 150, 255][i])
        for f in range(8):
            w, h = 64 + i * 8, 64 + f * 6
            s.add_cel(i, f, (i * 13 + f * 5) % 64, (i * 7) % 64, w, h,
                      rgba(w, h, lambda x, y: ((x // 4 * 24 + i * 40) % 256, (y // 4 * 16 + f * 30) % 256, (x // 8 + y // 8) * 20 % 256, 255 if (x // 8 + y // 8) % 3 else 90)))
    out["big"] = s
    return out


def tag_sequence(tag, n, loop):
    """The first n frames a tag plays. loop: repeat for ever (a 0 in the file means for ever too); else as the file says,
    with 0 meaning once (ping-pong: once each way)."""
    a, b, d, rep = tag.start, tag.end, tag.direction, tag.repeat
    if loop:
        rep = 10 ** 9
    elif rep == 0:
        rep = 2 if d >= 2 else 1
    fwd = d in (0, 2)
    seq = []
    f = a if fwd else b
    passes = 1
    while len(seq) < n:
        seq.append(f)
        end = b if fwd else a
        if f == end:
            if passes >= rep:
                break
            passes += 1
            if d >= 2:
                fwd = not fwd
                if a == b: continue
                f = f + (1 if fwd else -1)
            else:
                f = a if fwd else b
        else:
            f += 1 if fwd else -1
    return seq


def render_with(r, f, hide=(), show=(), only=None, palette=None, compose=None):
    """Our renderer with GMAseprite's layer options (hide, show, only, palette), for reference pictures of them."""
    import copy
    r = copy.deepcopy(r)
    layers = r["layers"]
    n = len(layers)
    parent = []
    stack = []
    for i, ly in enumerate(layers):
        while len(stack) > ly["level"]: stack.pop()
        parent.append(stack[-1] if stack else -1)
        if ly["kind"] == 1: stack.append(i)
    own = [bool(ly["flags"] & 1) and not ly["flags"] & 64 for ly in layers]
    for i, ly in enumerate(layers):
        if ly["name"] in show: own[i] = True
        if ly["name"] in hide: own[i] = False
    if only is not None:
        named = [ly["name"] in only for ly in layers]
        for i in range(n):
            if named[i]: own[i] = layers[i]["name"] not in hide
        def inside(i, g):
            p = parent[i]
            while p >= 0:
                if p == g: return True
                p = parent[p]
            return False
        for i in range(n):
            ok = named[i] or any(named[p] for p in range(n) if inside(i, p))
            if not ok and layers[i]["kind"] == 1 and any(named[j] and inside(j, i) for j in range(n)):
                ok = True
                own[i] = True
            if not ok: own[i] = False
    for i, ly in enumerate(layers):
        ly["flags"] = (ly["flags"] & ~65) | (1 if own[i] else 0)
    if palette is not None:
        r["palettes"] = {k: palette for k in r["palettes"]}
    return render(r, f, compose)


OPTION_CASES = [
    ("basic", 1, {"hide": ["Body"]}),
    ("basic", 0, {"show": ["Hidden"]}),
    ("basic", 1, {"show": ["Ref"], "hide": ["Back"]}),
    ("groups", 0, {"only": ["Group B (hidden)"]}),
    ("groups", 1, {"only": ["a2", "c1 (hidden)"]}),
    ("groups", 0, {"compose_groups": True}),
    ("groups_composed", 1, {"compose_groups": False}),
    ("indexed", 2, {"palette": "reversed"}),
    ("tilemap", 0, {"hide": ["Sky"]}),
]


def write_rgba(img, path):
    with open(path, "wb") as f:
        f.write(bytes(v for p in img for v in p))


def main():
    os.makedirs(os.path.join(OUT, "ref"), exist_ok=True)
    png = os.path.join(ROOT, "tools", "out", "ref_png")
    os.makedirs(png, exist_ok=True)
    expect = {}
    read_back = {}
    for name, s in files().items():
        path = os.path.join(OUT, name + ".aseprite")
        s.save(path)
        with open(path, "rb") as f:
            r = read(f.read())
        read_back[name] = r
        e = {"w": r["w"], "h": r["h"], "depth": r["depth"], "durations": r["frames"],
             "layers": [{"name": l["name"], "kind": l["kind"], "level": l["level"], "blend": l["blend"], "opacity": l["opacity"],
                         "visible": bool(l["flags"] & 1), "user_data": l["user_data"]} for l in r["layers"]],
             "tags": [{"name": t["name"], "from": t["from"], "to": t["to"], "direction": t["direction"], "repeat": t["repeat"],
                       "color": t["color"], "user_data": t["user_data"]} for t in r["tags"]],
             "slices": r["slices"], "user_data": r["user_data"], "transparent": r["transparent"],
             "palette": [list(p) for p in r["palettes"].get(0, [])],
             "sequences": {t.name: {"loop": tag_sequence(t, 30, True), "once": tag_sequence(t, 60, False)} for t in s.tags},
             "cels": {"%d_%d" % k: {"x": c["x"], "y": c["y"], "opacity": c["opacity"], "z": c["z"], "user_data": c["user_data"]}
                      for k, c in r["cels"].items()}}
        for f in range(len(r["frames"])):
            img = render(r, f)
            write_rgba(img, os.path.join(OUT, "ref", "%s_%d.rgba" % (name, f)))
            to_png(img, r["w"], r["h"], os.path.join(png, "%s_%d.png" % (name, f)))
        expect[name] = e
        print("%-16s %2d frames %6d bytes" % (name, len(r["frames"]), os.path.getsize(path)))
    cases = []
    for i, (name, f, opt) in enumerate(OPTION_CASES):
        r = read_back[name]
        pal = None
        if opt.get("palette") == "reversed":
            pal = list(reversed(r["palettes"][0]))
        img = render_with(r, f, opt.get("hide", ()), opt.get("show", ()), opt.get("only"), pal, opt.get("compose_groups"))
        ref = "option_%d" % i
        write_rgba(img, os.path.join(OUT, "ref", ref + ".rgba"))
        to_png(img, r["w"], r["h"], os.path.join(png, ref + ".png"))
        cases.append({"file": name, "frame": f, "options": opt, "ref": ref})
    expect["__options"] = cases

    def clean(v):
        # numbers beyond 2^53 can't be kept exactly by JSON readers: the game gives them as text. Every key gets "k" in front:
        # browsers lose some names (such as "x") when they read JSON.
        if isinstance(v, dict): return {"k" + str(k): clean(x) for k, x in v.items()}
        if isinstance(v, (list, tuple)): return [clean(x) for x in v]
        if isinstance(v, int) and not isinstance(v, bool) and abs(v) > 2 ** 53: return str(v)
        return v
    with open(os.path.join(OUT, "expect.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(clean(expect), f, ensure_ascii=False, separators=(",", ":"))
    # damaged files
    with open(os.path.join(OUT, "basic.aseprite"), "rb") as f:
        good = f.read()
    bad = {"bad_short.aseprite": good[:100], "bad_cut.aseprite": good[:len(good) // 2], "bad_magic.aseprite": good[:4] + b"\0\0" + good[6:],
           "bad_zlib.aseprite": bytes(b ^ 0x5A if 600 < i < 700 else b for i, b in enumerate(good)), "bad_empty.aseprite": b""}
    for k, v in bad.items():
        with open(os.path.join(OUT, k), "wb") as f:
            f.write(v)
    for old in os.listdir(os.path.join(OUT, "ref")):
        if old.endswith(".png"): os.remove(os.path.join(OUT, "ref", old))
    print("ok")


if __name__ == "__main__":
    main()
