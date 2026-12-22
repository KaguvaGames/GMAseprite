# GMAseprite: notes for whoever works on it next

## Where things are

- `source/GMAseprite_gml/scripts/GMAseprite*`: the library (copy these seven scripts into a game).
  - `GMAseprite`: loading, freeing, lookups, `ASEPRITE_VERSION`.
  - `GMAseprite_read`: the file parser (`__aseprite_parse`).
  - `GMAseprite_unpack`: zlib (`buffer_decompress` on native platforms, an inflate in GML in browsers).
  - `GMAseprite_render`: the compositor (blend modes, groups, tilemaps) and sprite making.
  - `GMAseprite_play`: tag players.
  - `GMAseprite_slice`: slices and 9-slices.
  - `GMAseprite_live`: live reload.
- `scripts/scr_tests`: the self-test. `scripts/scr_demo`: the demo. `objects/obj_app` runs one or the other.
- `datafiles/test`: test files written by `tools/make_test_files.py`, with `expect.json` and reference pictures (`ref/*.rgba`).
  `datafiles/test/asefile`: test files of the Rust crate asefile (MIT) with pictures Aseprite exported, made by
  `tools/import_asefile_samples.py`.
- `datafiles/demo`: the knight and the window, written by `tools/make_demo_files.py`.
- `tools/asefile.py`: our own writer, reader and reference renderer for the format (Python). `tools/check_renderer.py`
  compares it with Aseprite's own pictures from the asefile crate.
- `tools/gen_project.py` writes the `.yyp` and `.yy` files: run it after adding scripts or included files. Never use
  `gm-cli resourcetool`.

## How it is tested

The self-test (`-autotest`, `GMASEPRITE_AUTOTEST=1`, `?autotest=1`, or `autotest` in an included `demo_switches.txt`)
writes `gmaseprite_log.txt` ending with `RESULT=PASS` or `RESULT=FAIL`.

| Platform | Command |
|---|---|
| Windows | `tools/windows/run_windows.ps1 -Work <folder>` (from SSH: `run_task.ps1`, which runs it in the desktop session) |
| macOS | `bash tools/mac/run_mac.sh <work folder>` |
| iOS simulator | `bash tools/mac/run_ios_sim.sh <work folder>` |
| Linux | build with GameMaker for Linux, then `bash tools/linux/run_linux.sh <folder>` |
| HTML5 | `tools/web/run_web.ps1` (headless Edge; the page posts its log to a small local server) |
| Android | `tools/windows/apk.ps1 -Autotest -Out <folder>`, then install the APK and read the log in logcat (`[gmaseprite]` lines) |

The pictures are not compared with Aseprite itself: we have no licence for it. They are compared with our own Python
renderer, and the asefile test files are compared with pictures that Aseprite 1.2.25 exported. The Python renderer
matches 36 of those 39 pictures. The other three are hue and saturation, which Aseprite 1.3 computes differently.

## Traps found while making it (GameMaker)

- **Struct and array literals don't evaluate their values from left to right.** `{ x: buffer_read(...), y: buffer_read(...) }`
  read the fields in the wrong order (seen on Windows; never rely on the order anywhere). Read into locals first
  (`__aseprite_reads`).
- **`div` in browsers is `~~(~~a / ~~b)`:** both numbers are cut to 32-bit signed integers. A pixel read as `buffer_u32` with
  alpha 128 or more came apart. The library uses `floor(a / b)`, and in the pixel loop `(v - v mod 256) / 256`, which is
  about 4 times faster than `floor()` in the VM. `mod` is a plain `%` and is safe.
- **`buffer_u32` reads in browsers give a 64-bit object, and comparisons with it fail for some values.** A palette entry
  at index 30 was never written (`e < k` was false). In browsers 32-bit numbers are read as two u16 halves
  (`__aseprite_u32`). Only in browsers: on the other platforms `hi * 65536` overflows as a 32-bit integer.
- **`v >= 0` uses GameMaker's tolerance of 0.00001**, so `floor` of -1e-12 gave -1 where C's `int()` gives 0 (HSL modes). Use
  `sign(v) >= 0` for exact sign tests. GML also has no `1e300` literal.
- Locals named `depth`, `speed`, `x`, `y` or `layer` don't compile in scripts ("cannot redeclare a builtin variable").
- `option_*_interpolate_pixels` must be off for pixel art: stretched 9-slices came out blurred.

## Machines (Kaguva Games' own set-up)

Builds went through the shared queues of the test machines (Windows PC, Mac mini with the iOS simulator and the Android
emulator, an Ubuntu VM). The Mac's simulator list has a device-specific iOS runtime (`iOS-27-2-iPhone19-4`):
`run_ios_sim.sh` skips runtimes like that.
