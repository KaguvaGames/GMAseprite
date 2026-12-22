"""Checks tools/asefile.py, the Python renderer that draws the self-test's reference pictures, against pictures that
Aseprite itself exported: the test files of the Rust crate asefile (MIT, https://github.com/alpine-alpaca/asefile).

    python tools/check_renderer.py <asefile>/tests/data

Expected: every picture equal, except blend_hue, blend_saturation and blend_saturation_bug. Aseprite 1.2.25 exported
those with a saturation formula that Aseprite 1.3 replaced, and GMAseprite follows 1.3.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asefile import read, render
from PIL import Image


def main(src):
    same = differ = 0
    for f in sorted(os.listdir(src)):
        if not f.endswith(".png") or ".actual" in f: continue
        base = f[:-4]
        name, frame = base, 0
        if not os.path.exists(os.path.join(src, name + ".aseprite")):
            head, _, tail = base.rpartition("_")
            if not tail.isdigit() or not os.path.exists(os.path.join(src, head + ".aseprite")): continue
            name, frame = head, int(tail) - 1
        s = read(open(os.path.join(src, name + ".aseprite"), "rb").read())
        im = Image.open(os.path.join(src, f)).convert("RGBA")
        if im.size != (s["w"], s["h"]): continue   # sprite sheets and tilesets, not one frame
        ref, got = im.tobytes(), bytes(v for p in render(s, frame) for v in p)
        bad = sum(1 for i in range(0, len(ref), 4) if ref[i:i + 4] != got[i:i + 4] and not (ref[i + 3] == 0 and got[i + 3] == 0))
        print("same  " if bad == 0 else "DIFFER", f, "frame", frame, "" if bad == 0 else "(%d pixels)" % bad)
        same += bad == 0
        differ += bad != 0
    print(same, "same,", differ, "differ")


if __name__ == "__main__":
    main(sys.argv[1])
