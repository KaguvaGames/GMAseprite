"""Copies the test files of the Rust crate asefile (MIT licence, https://github.com/alpine-alpaca/asefile), with the
pictures Aseprite exported from them, into the self-test: datafiles/test/asefile/.

    python tools/import_asefile_samples.py <asefile>/tests/data

The pictures become zlib-packed raw RGBA (.rgba.z), as the self-test reads them on every platform. Left out: the hue and saturation
blend pictures, which Aseprite 1.2.25 exported with a formula that Aseprite 1.3 changed.
"""
import os, shutil, struct, sys, zlib
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "source", "GMAseprite_gml", "datafiles", "test", "asefile")
OLD = {"blend_hue", "blend_saturation", "blend_saturation_bug"}


def main(src):
    if os.path.isdir(OUT): shutil.rmtree(OUT)
    os.makedirs(OUT)
    rows = []
    for f in sorted(os.listdir(src)):
        if not f.endswith(".png") or ".actual" in f: continue
        base = f[:-4]
        name, frame = base, 0
        if not os.path.exists(os.path.join(src, name + ".aseprite")):
            head, _, tail = base.rpartition("_")
            if not tail.isdigit() or not os.path.exists(os.path.join(src, head + ".aseprite")): continue
            name, frame = head, int(tail) - 1
        if name in OLD: continue
        im = Image.open(os.path.join(src, f)).convert("RGBA")
        w, h = struct.unpack_from("<HH", open(os.path.join(src, name + ".aseprite"), "rb").read(), 8)
        if im.size != (w, h): continue   # sprite sheets and tilesets, not one frame
        out = name.lower().replace("-", "_")
        shutil.copy(os.path.join(src, name + ".aseprite"), os.path.join(OUT, out + ".aseprite"))
        open(os.path.join(OUT, "%s_%d.rgba.z" % (out, frame)), "wb").write(zlib.compress(im.tobytes(), 9))
        rows.append("%s %d %d %d" % (out, frame, im.width, im.height))
    open(os.path.join(OUT, "list.txt"), "w", newline="\n").write("\n".join(rows) + "\n")
    shutil.copy(os.path.join(os.path.dirname(os.path.dirname(src.rstrip("/\\"))), "LICENSE"), os.path.join(OUT, "license_asefile.txt"))
    print(len(rows), "pictures")


if __name__ == "__main__":
    main(sys.argv[1])
