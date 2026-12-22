"""Aseprite files in Python, for GMAseprite's tests: a writer (to make test files for every feature) and a reader with a
renderer that follows Aseprite's documented file format and its blending rules, in integer steps like Aseprite's.

This is our own code, written from the public file format description
(https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md) and the usual blend mode formulas.

    from asefile import Sprite, read, render
"""
import math, struct, zlib

# ---- writing --------------------------------------------------------------------------------------------------------

BLEND = ["normal", "multiply", "screen", "overlay", "darken", "lighten", "color_dodge", "color_burn", "hard_light",
         "soft_light", "difference", "exclusion", "hue", "saturation", "color", "luminosity", "addition", "subtract", "divide"]


def _s(text):
    b = text.encode("utf-8")
    return struct.pack("<H", len(b)) + b


class UserData:
    def __init__(self, text=None, color=None, props=None):
        self.text, self.color, self.props = text, color, props   # props: {key: {name: (type, value)}}, key 0 = user's own


def _prop_value(t, v):
    if t == 1: return struct.pack("<B", 1 if v else 0)
    if t == 2: return struct.pack("<b", v)
    if t == 3: return struct.pack("<B", v)
    if t == 4: return struct.pack("<h", v)
    if t == 5: return struct.pack("<H", v)
    if t == 6: return struct.pack("<i", v)
    if t == 7: return struct.pack("<I", v)
    if t == 8: return struct.pack("<q", v)
    if t == 9: return struct.pack("<Q", v)
    if t == 10: return struct.pack("<i", int(round(v * 65536)))
    if t == 11: return struct.pack("<f", v)
    if t == 12: return struct.pack("<d", v)
    if t == 13: return _s(v)
    if t == 14: return struct.pack("<ii", *v)
    if t == 15: return struct.pack("<ii", *v)
    if t == 16: return struct.pack("<iiii", *v)
    if t == 17:   # vector: (element type or 0, [values]) ; with 0 each value is (type, value)
        et, items = v
        out = struct.pack("<IH", len(items), et)
        for it in items:
            out += struct.pack("<H", it[0]) + _prop_value(*it) if et == 0 else _prop_value(et, it)
        return out
    if t == 18:   # nested map {name: (type, value)}
        return struct.pack("<I", len(v)) + _props(v)
    if t == 19: return bytes(v)
    raise ValueError(t)


def _props(m):
    out = b""
    for name, (t, v) in m.items():
        out += _s(name) + struct.pack("<H", t) + _prop_value(t, v)
    return out


def _user_data(u):
    flags = (1 if u.text is not None else 0) | (2 if u.color is not None else 0) | (4 if u.props else 0)
    out = struct.pack("<I", flags)
    if u.text is not None: out += _s(u.text)
    if u.color is not None: out += bytes(u.color)
    if u.props:
        maps = b""
        for key, m in u.props.items():
            maps += struct.pack("<II", key, len(m)) + _props(m)
        out += struct.pack("<II", 8 + len(maps), len(u.props)) + maps
    return out


class Layer:
    def __init__(self, name, kind=0, level=0, visible=True, background=False, blend=0, opacity=255, tileset=0,
                 user_data=None, reference=False, flags=None):
        self.name, self.kind, self.level, self.blend, self.opacity, self.tileset = name, kind, level, blend, opacity, tileset
        self.flags = flags if flags is not None else (1 if visible else 0) | 2 | (8 if background else 0) | (64 if reference else 0)
        self.user_data = user_data


class Cel:
    """kind: 'image' (pixels: bytes, w, h), 'raw' (same, not packed), 'link' (link: frame), 'tilemap' (tiles: list, w, h)."""
    def __init__(self, layer, frame, x=0, y=0, w=0, h=0, pixels=b"", opacity=255, kind="image", link=0, zindex=0,
                 user_data=None, tiles=None, extra=None):
        self.layer, self.frame, self.x, self.y, self.w, self.h = layer, frame, x, y, w, h
        self.pixels, self.opacity, self.kind, self.link, self.zindex = pixels, opacity, kind, link, zindex
        self.user_data, self.tiles, self.extra = user_data, tiles, extra


class Tag:
    def __init__(self, name, start, end, direction=0, repeat=0, color=(0, 0, 0), user_data=None):
        self.name, self.start, self.end, self.direction, self.repeat = name, start, end, direction, repeat
        self.color, self.user_data = color, user_data


class Slice:
    """keys: list of (frame, x, y, w, h, center (x, y, w, h) or None, pivot (x, y) or None)."""
    def __init__(self, name, keys, user_data=None):
        self.name, self.keys, self.user_data = name, keys, user_data


class Tileset:
    def __init__(self, tid, tw, th, tiles, name="tiles", base=1, flags=6, user_data=None, tile_user_data=None):
        # tiles: list of pixel byte strings (tw * th pixels each, in the sprite's format); tile 0 must be empty
        self.tid, self.tw, self.th, self.tiles, self.name, self.base, self.flags = tid, tw, th, tiles, name, base, flags
        self.user_data, self.tile_user_data = user_data, tile_user_data


class Sprite:
    def __init__(self, w, h, depth=32, frames=1, durations=None, flags=1, transparent=0, palette=None, grid=(0, 0, 16, 16),
                 pixel_ratio=(1, 1), user_data=None, old_palette=None, speed=100, profile=1):
        self.w, self.h, self.depth, self.flags, self.transparent = w, h, depth, flags, transparent
        self.durations = list(durations) if durations else [100] * frames
        self.palette = palette or []          # list of (r, g, b, a) or (r, g, b, a, name)
        self.palette_changes = {}             # frame -> (first index, [entries])
        self.grid, self.pixel_ratio, self.user_data = grid, pixel_ratio, user_data
        self.old_palette, self.speed, self.profile = old_palette, speed, profile   # old_palette: None, 4 or 0x11
        self.layers, self.cels, self.tags, self.slices, self.tilesets = [], [], [], [], []
        self.external = []                    # (id, type, name)
        self.zero_frame_durations = False     # write 0 durations (old files) so readers fall back to "speed"

    def add_layer(self, *a, **k):
        self.layers.append(Layer(*a, **k))
        return len(self.layers) - 1

    def add_cel(self, *a, **k):
        c = Cel(*a, **k)
        self.cels.append(c)
        return c

    # -- bytes
    def _palette_chunk(self, first, entries, total):
        out = struct.pack("<III", total, first, first + len(entries) - 1) + bytes(8)
        for e in entries:
            name = e[4] if len(e) > 4 else None
            out += struct.pack("<HBBBB", 1 if name else 0, e[0], e[1], e[2], e[3] if len(e) > 3 else 255)
            if name: out += _s(name)
        return self._chunk(0x2019, out)

    @staticmethod
    def _chunk(kind, data):
        return struct.pack("<IH", len(data) + 6, kind) + data

    def _cel_chunks(self, c):
        out = struct.pack("<HhhBHh", c.layer, c.x, c.y, c.opacity, {"raw": 0, "link": 1, "image": 2, "tilemap": 3}[c.kind], c.zindex) + bytes(5)
        if c.kind == "raw":
            out += struct.pack("<HH", c.w, c.h) + c.pixels
        elif c.kind == "image":
            out += struct.pack("<HH", c.w, c.h) + zlib.compress(c.pixels, 9)
        elif c.kind == "link":
            out += struct.pack("<H", c.link)
        else:
            data = b"".join(struct.pack("<I", t) for t in c.tiles)
            out += struct.pack("<HHHIIII", c.w, c.h, 32, 0x1fffffff, 0x80000000, 0x40000000, 0x20000000) + bytes(10) + zlib.compress(data, 9)
        chunks = [self._chunk(0x2005, out)]
        if c.extra:
            chunks.append(self._chunk(0x2006, struct.pack("<Iiiii", 1, *[int(v * 65536) for v in c.extra]) + bytes(16)))
        if c.user_data:
            chunks.append(self._chunk(0x2020, _user_data(c.user_data)))
        return chunks

    def to_bytes(self):
        frames = []
        for f in range(len(self.durations)):
            chunks = []
            if f == 0:
                if self.profile is not None:
                    chunks.append(self._chunk(0x2007, struct.pack("<HHi", self.profile, 0, 0) + bytes(8)))
                if self.external:
                    d = struct.pack("<I", len(self.external)) + bytes(8)
                    for eid, et, name in self.external:
                        d += struct.pack("<IB", eid, et) + bytes(7) + _s(name)
                    chunks.append(self._chunk(0x2008, d))
                if self.palette:
                    if self.old_palette == 4:
                        d = struct.pack("<HBB", 1, 0, len(self.palette) % 256) + b"".join(bytes(e[:3]) for e in self.palette)
                        chunks.append(self._chunk(0x0004, d))
                    elif self.old_palette == 0x11:
                        d = struct.pack("<HBB", 1, 0, len(self.palette) % 256) + b"".join(bytes(v * 63 // 255 for v in e[:3]) for e in self.palette)
                        chunks.append(self._chunk(0x0011, d))
                    else:
                        chunks.append(self._palette_chunk(0, self.palette, len(self.palette)))
                if self.user_data:
                    chunks.append(self._chunk(0x2020, _user_data(self.user_data)))
                for ts in self.tilesets:
                    pix = b"".join(ts.tiles)
                    packed = zlib.compress(pix, 9)
                    d = struct.pack("<IIIHHh", ts.tid, ts.flags, len(ts.tiles), ts.tw, ts.th, ts.base) + bytes(14) + _s(ts.name)
                    if ts.flags & 2:
                        d += struct.pack("<I", len(packed)) + packed
                    chunks.append(self._chunk(0x2023, d))
                    if ts.user_data or ts.tile_user_data:
                        chunks.append(self._chunk(0x2020, _user_data(ts.user_data or UserData())))
                        for u in ts.tile_user_data or []:
                            chunks.append(self._chunk(0x2020, _user_data(u or UserData())))
                for ly in self.layers:
                    d = struct.pack("<HHHHHHB", ly.flags, ly.kind, ly.level, 0, 0, ly.blend, ly.opacity) + bytes(3) + _s(ly.name)
                    if ly.kind == 2: d += struct.pack("<I", ly.tileset)
                    if self.flags & 4: d += bytes(16)
                    chunks.append(self._chunk(0x2004, d))
                    if ly.user_data: chunks.append(self._chunk(0x2020, _user_data(ly.user_data)))
            elif f in self.palette_changes:
                first, entries = self.palette_changes[f]
                chunks.append(self._palette_chunk(first, entries, max(len(self.palette), first + len(entries))))
            for c in self.cels:
                if c.frame == f:
                    chunks += self._cel_chunks(c)
            if f == 0 and self.tags:
                d = struct.pack("<H", len(self.tags)) + bytes(8)
                for t in self.tags:
                    d += struct.pack("<HHBH", t.start, t.end, t.direction, t.repeat) + bytes(6) + bytes(t.color) + b"\0" + _s(t.name)
                chunks.append(self._chunk(0x2018, d))
                for t in self.tags:
                    chunks.append(self._chunk(0x2020, _user_data(t.user_data or UserData(color=tuple(t.color) + (255,)))))
            if f == 0:
                for sl in self.slices:
                    flags = (1 if any(k[5] for k in sl.keys) else 0) | (2 if any(k[6] for k in sl.keys) else 0)
                    d = struct.pack("<III", len(sl.keys), flags, 0) + _s(sl.name)
                    for k in sl.keys:
                        d += struct.pack("<IiiII", k[0], k[1], k[2], k[3], k[4])
                        if flags & 1: d += struct.pack("<iiII", *(k[5] or (0, 0, 0, 0)))
                        if flags & 2: d += struct.pack("<ii", *(k[6] or (0, 0)))
                    chunks.append(self._chunk(0x2022, d))
                    if sl.user_data: chunks.append(self._chunk(0x2020, _user_data(sl.user_data)))
            body = b"".join(chunks)
            n = len(chunks)
            dur = 0 if self.zero_frame_durations else self.durations[f]
            frames.append(struct.pack("<IHHHHI", 16 + len(body), 0xF1FA, min(n, 0xFFFF), dur, 0, n) + body)
        data = b"".join(frames)
        ncolors = len(self.palette) if self.palette else 0
        head = struct.pack("<IHHHHHIHIIB3sHBBhhHH", 128 + len(data), 0xA5E0, len(self.durations), self.w, self.h, self.depth,
                           self.flags, self.speed, 0, 0, self.transparent, bytes(3), ncolors % 65536, self.pixel_ratio[0],
                           self.pixel_ratio[1], self.grid[0], self.grid[1], self.grid[2], self.grid[3]) + bytes(84)
        assert len(head) == 128
        return head + data

    def save(self, path):
        with open(path, "wb") as f:
            f.write(self.to_bytes())


# ---- reading --------------------------------------------------------------------------------------------------------

class R:
    def __init__(self, b, at=0):
        self.b, self.at = b, at

    def take(self, fmt):
        v = struct.unpack_from("<" + fmt, self.b, self.at)
        self.at += struct.calcsize("<" + fmt)
        return v if len(v) > 1 else v[0]

    def bytes(self, n):
        v = self.b[self.at:self.at + n]
        self.at += n
        return v

    def text(self):
        n = self.take("H")
        return self.bytes(n).decode("utf-8")


def _read_value(r, t):
    if t == 1: return r.take("B") != 0
    f = {2: "b", 3: "B", 4: "h", 5: "H", 6: "i", 7: "I", 8: "q", 9: "Q", 11: "f", 12: "d"}
    if t in f: return r.take(f[t])
    if t == 10: return r.take("i") / 65536
    if t == 13: return r.text()
    if t in (14, 15): return list(r.take("ii"))
    if t == 16: return list(r.take("iiii"))
    if t == 17:
        n, et = r.take("IH")
        return [_read_value(r, r.take("H")) if et == 0 else _read_value(r, et) for _ in range(n)]
    if t == 18:
        return _read_map(r, r.take("I"))
    if t == 19: return r.bytes(16).hex()
    raise ValueError("property type %d" % t)


def _read_map(r, n):
    m = {}
    for _ in range(n):
        name = r.text()
        m[name] = _read_value(r, r.take("H"))
    return m


def _read_user_data(r):
    flags = r.take("I")
    u = {}
    if flags & 1: u["text"] = r.text()
    if flags & 2: u["color"] = list(r.take("BBBB"))
    if flags & 4:
        r.take("I")
        n = r.take("I")
        props = {}
        for _ in range(n):
            key, count = r.take("II")
            props[key] = _read_map(r, count)
        u["properties"] = props
    return u


def read(data):
    """Everything in an .aseprite file as plain Python values. Pixels stay in the file's own format."""
    r = R(data)
    size, magic, nframes, w, h, depth, flags, speed = r.take("IHHHHHIH")
    if magic != 0xA5E0: raise ValueError("not an Aseprite file")
    r.take("II")
    transparent = r.take("B"); r.bytes(3)
    ncolors, pw, ph, gx, gy, gw, gh = r.take("HBBhhHH")
    r.at = 128
    s = {"w": w, "h": h, "depth": depth, "flags": flags, "transparent": transparent, "frames": [], "layers": [], "cels": {},
         "tags": [], "slices": [], "tilesets": {}, "palettes": {}, "user_data": None, "pixel_ratio": (pw, ph), "grid": (gx, gy, gw, gh)}
    palette = [(0, 0, 0, 255)] * (ncolors if ncolors else 256) if depth == 8 else []
    for f in range(nframes):
        start = r.at
        fsize, fmagic, old, dur, _, new = r.take("IHHHHI")
        if fmagic != 0xF1FA: raise ValueError("bad frame")
        n = new if new else old
        s["frames"].append(dur if dur else speed)
        # new palettes win over old ones in the same frame
        has_new = False
        at = r.at
        for _ in range(n):
            cs, ct = struct.unpack_from("<IH", data, at)
            if ct == 0x2019: has_new = True
            at += cs
        last = None
        tag_ud = 0
        tileset_ud = None
        changed = False
        for _ in range(n):
            cstart = r.at
            cs, ct = r.take("IH")
            end = cstart + cs
            if ct == 0x2019:
                total, first, last_i = r.take("III"); r.bytes(8)
                palette = list(palette) + [(0, 0, 0, 255)] * max(0, total - len(palette))
                palette = palette[:total]
                for i in range(first, last_i + 1):
                    ef, cr, cg, cb, ca = r.take("HBBBB")
                    if ef & 1: r.text()
                    palette[i] = (cr, cg, cb, ca)
                changed = True
                last = ("sprite", None)
            elif ct in (0x0004, 0x0011) and not has_new:
                packets = r.take("H")
                i = 0
                palette = list(palette)
                for _ in range(packets):
                    skip, count = r.take("BB")
                    i += skip
                    for _ in range(count or 256):
                        cr, cg, cb = r.take("BBB")
                        if ct == 0x0011: cr, cg, cb = (v * 255 // 63 for v in (min(cr, 63), min(cg, 63), min(cb, 63)))
                        while len(palette) <= i: palette.append((0, 0, 0, 255))
                        palette[i] = (cr, cg, cb, 255)
                        i += 1
                changed = True
                last = ("sprite", None)
            elif ct == 0x2004:
                lf, kind, level, _, _, blend, opacity = r.take("HHHHHHB"); r.bytes(3)
                name = r.text()
                tsi = r.take("I") if kind == 2 else None
                # as Aseprite reads them: blend mode and opacity only for layers that are not the background, for groups only with
                # flag 2, and opacity only with flag 1
                if lf & 8 or (kind == 1 and not flags & 2):
                    blend, opacity = 0, 255
                if not flags & 1:
                    opacity = 255
                ly = {"name": name, "flags": lf, "kind": kind, "level": level, "blend": blend, "opacity": opacity, "tileset": tsi, "user_data": None}
                s["layers"].append(ly)
                last = ("layer", ly)
            elif ct == 0x2005:
                li, x, y, op, kind, z = r.take("HhhBHh"); r.bytes(5)
                c = {"layer": li, "x": x, "y": y, "opacity": op, "kind": kind, "z": z, "user_data": None}
                bpp = depth // 8
                if kind in (0, 2):
                    cw, ch = r.take("HH")
                    raw = r.bytes(end - r.at)
                    c.update(w=cw, h=ch, pixels=raw if kind == 0 else zlib.decompress(raw))
                    c["pixels"] = c["pixels"][:cw * ch * bpp]
                elif kind == 1:
                    c["link"] = r.take("H")
                elif kind == 3:
                    cw, ch, bits, idm, xm, ym, dm = r.take("HHHIIII"); r.bytes(10)
                    raw = zlib.decompress(r.bytes(end - r.at))
                    tiles = struct.unpack("<%d%s" % (cw * ch, {8: "B", 16: "H", 32: "I"}[bits]), raw[:cw * ch * bits // 8])
                    c.update(w=cw, h=ch, tiles=tiles, masks=(idm, xm, ym, dm))
                s["cels"][(li, f)] = c
                last = ("cel", c)
            elif ct == 0x2018:
                nt = r.take("H"); r.bytes(8)
                for _ in range(nt):
                    a, b, d, rep = r.take("HHBH"); r.bytes(6)
                    col = r.take("BBB"); r.take("B")
                    s["tags"].append({"name": r.text(), "from": a, "to": b, "direction": d, "repeat": rep, "color": list(col) + [255], "user_data": None})
                last = ("tags", None)
                tag_ud = 0
            elif ct == 0x2020:
                u = _read_user_data(r)
                kind, obj = last if last else ("sprite", None)
                if kind == "tags":
                    if tag_ud < len(s["tags"]):
                        s["tags"][tag_ud]["user_data"] = u
                        if "color" in u: s["tags"][tag_ud]["color"] = u["color"]
                    tag_ud += 1
                elif kind == "tileset":
                    if tileset_ud is None:
                        obj["user_data"] = u
                        tileset_ud = 0
                    else:
                        obj["tile_user_data"].append(u)
                elif kind == "sprite":
                    s["user_data"] = u
                else:
                    obj["user_data"] = u
            elif ct == 0x2022:
                nk, sf, _ = r.take("III")
                sl = {"name": r.text(), "flags": sf, "keys": [], "user_data": None}
                for _ in range(nk):
                    kf, kx, ky, kw, kh = r.take("IiiII")
                    k = {"frame": kf, "x": kx, "y": ky, "w": kw, "h": kh}
                    if sf & 1: k["center"] = list(r.take("iiII"))
                    if sf & 2: k["pivot"] = list(r.take("ii"))
                    sl["keys"].append(k)
                s["slices"].append(sl)
                last = ("slice", sl)
            elif ct == 0x2023:
                tid, tf, nt, tw, th, base = r.take("IIIHHh"); r.bytes(14)
                ts = {"id": tid, "flags": tf, "count": nt, "tw": tw, "th": th, "base": base, "name": r.text(), "user_data": None, "tile_user_data": []}
                if tf & 1: r.take("II")
                if tf & 2:
                    ln = r.take("I")
                    ts["pixels"] = zlib.decompress(r.bytes(ln))
                s["tilesets"][tid] = ts
                last = ("tileset", ts)
                tileset_ud = None
            r.at = end
        if changed or f == 0:
            s["palettes"][f] = list(palette)
        r.at = start + fsize
    return s


# ---- rendering (Aseprite's integer blending) ----------------------------------------------------------------------

def mul(a, b):
    t = a * b + 128
    return ((t >> 8) + t) >> 8          # Python's >> floors, like C on negative numbers


def div8(a, b):
    return (a * 255 + b // 2) // b


def tdiv(a, b):
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b > 0) else -q


def normal(B, S, op):
    if B[3] == 0:
        return (S[0], S[1], S[2], mul(S[3], op))
    if S[3] == 0:
        return B
    sa = mul(S[3], op)
    ra = sa + B[3] - mul(B[3], sa)
    return (B[0] + tdiv((S[0] - B[0]) * sa, ra), B[1] + tdiv((S[1] - B[1]) * sa, ra), B[2] + tdiv((S[2] - B[2]) * sa, ra), ra)


def merge(B, S, op):
    if B[3] == 0:
        rgb = S[:3]
    elif S[3] == 0:
        rgb = B[:3]
    else:
        rgb = tuple(B[i] + mul(S[i] - B[i], op) for i in range(3))
    ra = B[3] + mul(S[3] - B[3], op)
    if ra == 0: rgb = (0, 0, 0)
    return (rgb[0], rgb[1], rgb[2], ra)


def _sep(f):
    return lambda B, S: tuple(f(B[i], S[i]) for i in range(3))


def _screen(b, s): return b + s - mul(b, s)
def _hard(b, s): return mul(b, s << 1) if s < 128 else _screen(b, (s << 1) - 255)
def _dodge(b, s):
    if b == 0: return 0
    s = 255 - s
    return 255 if b >= s else div8(b, s)
def _burn(b, s):
    if b == 255: return 255
    b = 255 - b
    return 0 if b >= s else 255 - div8(b, s)
def _soft(b, s):
    b, s = b / 255.0, s / 255.0
    d = ((16 * b - 12) * b + 4) * b if b <= 0.25 else math.sqrt(b)
    r = b - (1.0 - 2.0 * s) * b * (1.0 - b) if s <= 0.5 else b + (2.0 * s - 1.0) * (d - b)
    return int(r * 255 + 0.5)
def _divide(b, s):
    if b == 0: return 0
    return 255 if b >= s else div8(b, s)
def _excl(b, s):
    t = mul(b, s)
    return b + s - 2 * t


def _lum(c): return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]
def _sat(c): return max(c) - min(c)
def _clip(c):
    l = _lum(c); n = min(c); x = max(c)
    c = list(c)
    if n < 0: c = [l + (((v - l) * l) / (l - n)) for v in c]
    if x > 1: c = [l + (((v - l) * (1 - l)) / (x - l)) for v in c]
    return c
def _set_lum(c, l):
    d = l - _lum(c)
    return _clip([v + d for v in c])
def _set_sat(c, s):
    mn, mx = min(c), max(c)
    rg = mx - mn
    return [((v - mn) * s) / rg for v in c] if rg > 0.0 else [0.0, 0.0, 0.0]


def _hsl(kind):
    def f(B, S):
        b = [v / 255.0 for v in B[:3]]
        s = [v / 255.0 for v in S[:3]]
        if kind == 12: c = _set_lum(_set_sat(s, _sat(b)), _lum(b))
        elif kind == 13: c = _set_lum(_set_sat(b, _sat(s)), _lum(b))
        elif kind == 14: c = _set_lum(s, _lum(b))
        else: c = _set_lum(b, _lum(s))
        return tuple(int(255.0 * v) for v in c)
    return f


COLOR = {1: _sep(mul), 2: _sep(_screen), 3: _sep(lambda b, s: _hard(s, b)), 4: _sep(min), 5: _sep(max), 6: _sep(_dodge),
         7: _sep(_burn), 8: _sep(_hard), 9: _sep(_soft), 10: _sep(lambda b, s: abs(b - s)), 11: _sep(_excl), 12: _hsl(12),
         13: _hsl(13), 14: _hsl(14), 15: _hsl(15), 16: _sep(lambda b, s: min(b + s, 255)), 17: _sep(lambda b, s: max(b - s, 0)),
         18: _sep(_divide)}


def blend(B, S, op, mode):
    """One pixel: backdrop B and source S as (r, g, b, a), opacity 0-255, Aseprite's blend mode number."""
    if mode == 0:
        return normal(B, S, op)
    if B[3] == 0:
        return normal(B, S, op)
    c = COLOR[mode](B, S)
    mixed = normal(B, (c[0], c[1], c[2], S[3]), op)
    n = normal(B, S, op)
    m = merge(n, mixed, B[3])
    return merge(m, mixed, mul(B[3], mul(S[3], op)))


def _palette_at(s, f):
    best = 0
    for k in s["palettes"]:
        if k <= f and k >= best: best = k
    return s["palettes"].get(best, [])


def _pixel(s, data, i, pal, is_bg):
    """Source pixel i of an image in the sprite's format, as RGBA; None where Aseprite skips it (its "mask colour")."""
    d = s["depth"]
    if d == 32:
        p = tuple(data[i * 4:i * 4 + 4])
        return None if p == (0, 0, 0, 0) else p
    if d == 16:
        v, a = data[i * 2], data[i * 2 + 1]
        return None if v == 0 and a == 0 else (v, v, v, a)
    k = data[i]
    if k == s["transparent"]:
        return None
    return tuple(pal[k]) if k < len(pal) else (0, 0, 0, 0)


def _visible(s, li):
    """A layer is shown when it and every group above it is visible."""
    layers = s["layers"]
    if not layers[li]["flags"] & 1: return False
    level = layers[li]["level"]
    for j in range(li - 1, -1, -1):
        if layers[j]["level"] < level:
            if not layers[j]["flags"] & 1: return False
            level = layers[j]["level"]
            if level == 0: break
    return True


def _children(s):
    """Tree of layers: list of (index, children) at the root, each in bottom-to-top order."""
    root = []
    stack = [(-1, root)]
    for i, ly in enumerate(s["layers"]):
        node = (i, [])
        while len(stack) - 1 > ly["level"]: stack.pop()
        stack[-1][1].append(node)
        if ly["kind"] == 1:
            stack.append(node)
    return root


def _cel(s, li, f):
    c = s["cels"].get((li, f))
    for _ in range(len(s["frames"]) + 1):
        if c is None or c["kind"] != 1: return c
        c = s["cels"].get((li, c["link"]))
    return None


def _draw_cel(s, img, li, f, pal):
    """Draws one cel into img (a list of RGBA tuples, w*h) with the layer's blend mode and opacity."""
    ly = s["layers"][li]
    c = _cel(s, li, f)
    if c is None: return
    is_bg = bool(ly["flags"] & 8)
    op = mul(c["opacity"], ly["opacity"] if (s["flags"] & 1) and not is_bg else 255)
    mode = 0 if is_bg else ly["blend"]
    W, H = s["w"], s["h"]
    if c["kind"] == 3:
        ts = s["tilesets"][ly["tileset"]]
        tw, th = ts["tw"], ts["th"]
        idm, xm, ym, dm = c["masks"]
        bpp = s["depth"] // 8
        for v in range(c["h"]):
            for u in range(c["w"]):
                t = c["tiles"][v * c["w"] + u]
                if t == 0: continue
                ti = t & idm
                if ti >= ts["count"]: continue
                tile = ts["pixels"][ti * tw * th * bpp:(ti + 1) * tw * th * bpp]
                for y in range(th):
                    for x in range(tw):
                        X, Y = c["x"] + u * tw + x, c["y"] + v * th + y
                        if not (0 <= X < W and 0 <= Y < H): continue
                        sx = tw - 1 - x if t & xm else x
                        sy = th - 1 - y if t & ym else y
                        if t & dm: sx, sy = sy, sx
                        p = _pixel(s, tile, sy * tw + sx, pal, is_bg)
                        if p is not None:
                            img[Y * W + X] = blend(img[Y * W + X], p, op, mode)
        return
    for y in range(c["h"]):
        Y = c["y"] + y
        if not (0 <= Y < H): continue
        for x in range(c["w"]):
            X = c["x"] + x
            if not (0 <= X < W): continue
            p = _pixel(s, c["pixels"], y * c["w"] + x, pal, is_bg)
            if p is not None:
                img[Y * W + X] = blend(img[Y * W + X], p, op, mode)


def _plan(s, nodes, f, compose):
    """Aseprite's order of drawing: layer order plus each cel's z-index; groups opened unless they are composed."""
    items = []
    order = 0
    def add(node):
        nonlocal order
        order += 1
        li, kids = node
        if s["layers"][li]["kind"] == 1 and not compose:
            for k in kids: add(k)
        else:
            c = s["cels"].get((li, f))
            z = c["z"] if c else 0
            items.append([order, z, li, kids])
    for n in nodes: add(n)
    if any(it[1] != 0 for it in items):
        for it in items: it[0] += it[1]
        items.sort(key=lambda it: (it[0], it[1]))
    return [it for it in items if _visible(s, it[2]) and not (s["layers"][it[2]]["flags"] & 64)]


def _render_nodes(s, img, nodes, f, pal, compose):
    for _, _, li, kids in _plan(s, nodes, f, compose):
        ly = s["layers"][li]
        if ly["kind"] == 1:
            sub = [(0, 0, 0, 0)] * (s["w"] * s["h"])
            _render_nodes(s, sub, kids, f, pal, compose)
            for i, p in enumerate(sub):
                if p != (0, 0, 0, 0):
                    img[i] = blend(img[i], p, ly["opacity"], ly["blend"])
        else:
            _draw_cel(s, img, li, f, pal)


def render(s, f, compose=None):
    """Frame f as a list of (r, g, b, a). compose: draw groups as one picture each (the file's flag 2 when None)."""
    if compose is None: compose = bool(s["flags"] & 2)
    pal = _palette_at(s, f)
    bg = (0, 0, 0, 0)
    if s["depth"] == 8:
        for i, ly in enumerate(s["layers"]):
            if ly["flags"] & 8 and _visible(s, i):
                t = s["transparent"]
                bg = tuple(pal[t]) if t < len(pal) else (0, 0, 0, 0)
    img = [bg] * (s["w"] * s["h"])
    _render_nodes(s, img, _children(s), f, pal, compose)
    return img


def to_png(img, w, h, path):
    from PIL import Image
    im = Image.new("RGBA", (w, h))
    im.putdata([tuple(p) for p in img])
    im.save(path)
