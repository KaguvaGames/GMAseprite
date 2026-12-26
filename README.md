# GMAseprite

Files from the pixel art editor [Aseprite](https://www.aseprite.org) (`.aseprite`, `.ase`), loaded while your GameMaker game runs. Draw in Aseprite, save, and the game shows it: no exporting sprite sheets, no setting up frames and origins twice. Every function starts with `aseprite_`.

![The demo: a knight from an Aseprite file](docs/picture.png)

- **Pictures as Aseprite composes them, pixel for pixel:** layers with their visibility, opacity and all 19 blend modes, groups, cel opacity, z-index, linked cels, tilemaps with flipped tiles, and RGBA, greyscale and indexed colour, with zlib-packed cels.
- **Tags play as in Aseprite:** forward, reverse, ping-pong and reverse ping-pong, with Repeat, each frame's own duration, and calls when a frame changes or an animation ends.
- **Slices:** 9-slices become GameMaker nine-slice sprites, and pivots become origins. Read slices per frame for hit boxes and spawn points.
- **Everything else in the file:** user data and properties on the sprite, layers, cels, tags, slices and tiles; palettes that change per frame; colour swaps with another palette; showing hidden layers or only some layers.
- **Live reload:** save in Aseprite and the running game changes at once (Windows, macOS, Linux). Sprites keep their numbers, so instances that show them simply change.
- **Safe with damaged files:** a cut, wrong or empty file gives `undefined` and a message, never a crash or a hang.

It is all GML: nothing to build for each platform, and it runs in browsers too.

```gml
// Create
hero = aseprite_load("hero.aseprite", { pivot: "feet" });
sprite_index = aseprite_sprite(hero);       // a GameMaker sprite, as Aseprite draws it
anim = aseprite_player(hero, "walk");       // the tag, with its direction and durations
aseprite_live(true);                        // run from the IDE: save in Aseprite, see it here

// Step
aseprite_player_step(anim);
image_index = aseprite_player_frame(anim);

// a 9-slice window
panel = aseprite_slice_sprite(aseprite_load("panel.aseprite"), "window");
draw_sprite_stretched(panel, 0, 20, 20, 300, 120);
```

All functions: [docs/API.md](docs/API.md).

## When to use it

**A good choice for:**

- Seeing your art change in the running game as soon as you save it in Aseprite, on a computer.
- Mods and downloaded characters that come as Aseprite files, with their tags, layers and slices.
- Colour swaps and layers that you show or hide while the game runs.

**Better with something else:**

- Finished art that never changes: export a sprite sheet and import it as a normal sprite, so nothing is built while loading.
- Many big files on phones: putting together 8 frames of 128 x 128 with 6 layers took 1.8 s on a Pixel 9.
- Only frames, tags and slices: Juju Adams' AsepriteReader also reads these files in GML, so look at both.

## The demo

Open `source/GMAseprite_gml/GMAseprite.yyp` and run it. A knight from `datafiles/demo/hero.aseprite` walks and attacks with the tags of the file. It has a multiply shadow layer, a hat layer hidden in the file, three palettes and a hit box slice that changes per frame. Next to it is a window from a 9-slice that changes size.

- Walk with the arrow keys or A and D, or hold the left or right side of the screen.
- Space attacks, J hurts, P changes the palette, H shows the hat, B shows the hit box. The buttons at the bottom do the same.
- Run it from the IDE, then open `datafiles/demo/hero.aseprite` in Aseprite, change something and save. The game changes at once.

## Tested

The self-test checks about 3,600 things: every part of the format, every blend mode at many opacities, every tag direction,
9-slices drawn by GameMaker, damaged files, live reload, and pictures compared pixel by pixel. All platforms give the same
pixels.

| Platform | Result (22 December 2026) |
|---|---|
| Windows 11 | 3592 passed, 0 failed |
| macOS (Mac mini) | 3592 passed, 0 failed |
| Linux (Ubuntu 24.04) | 3592 passed, 0 failed |
| HTML5 (Microsoft Edge, headless) | 3577 passed, 0 failed |
| Android (emulator, Android 15, arm64) | 3577 passed, 0 failed |
| iOS (simulator, iOS 27.2) | 3577 passed, 0 failed |
| **iPhone 13** (real phone), VM and YYC | 3578 passed, 0 failed (both) |
| **Pixel 9** (real phone, Android 17), VM | 3578 passed, 0 failed |

Browsers and phones run 15 fewer checks: live reload is for desktop only. The real phones ran one check more (the
biggest file loads), added for their timing.

Still untested: Android with YYC, older or slower phones, and live reload on Linux desktops other than Ubuntu.

Times on the real phones:

| | iPhone 13 VM | iPhone 13 YYC | Pixel 9 VM |
|---|---|---|---|
| Biggest test file (525 KB, 256x256): load | 4 ms | 1 ms | 2 ms |
| Same file, compose the first frame | 751 ms | 202 ms | 865 ms |
| 128x128, 6 layers: compose all 8 frames | 1563 ms | 449 ms | 1843 ms |

Loading is quick; composing frames is the slow part. Do it when a file loads, not every step.

**What the pictures are compared with.** The results were **not** compared with Aseprite itself: we don't use it. They
were compared with:

- 94 reference pictures (every frame of the 16 test files) from our own renderer in Python (`tools/asefile.py`), written from Aseprite's public file
  specification and the arithmetic of its public source (blend modes, opacity, rounding).
- 36 pictures that Aseprite 1.2.25 exported from the test files of the Rust crate
  [asefile](https://github.com/alpine-alpaca/asefile) (MIT): all blend modes, groups, linked cels, tilemaps, palettes and
  colour formats. GMAseprite and our Python renderer both match all 36. Three of asefile's pictures are left out: the Hue
  and Saturation modes, which Aseprite 1.3 computes differently from 1.2.25. GMAseprite follows 1.3.

On Windows (GameMaker's VM) composing that 128x128 file takes about 0.5 s a frame. Make sprites once and draw them.

Set **Interpolate colours between pixels** off in Game Options, or stretched pixel art (9-slices too) comes out blurred.

## How it compares

GameMaker itself can't read Aseprite files while a game runs: `sprite_add` takes PNG, GIF and JPEG. These exist:

- Importers for the IDE (GM Link, and scripts that export sprite sheets) bring Aseprite art into a project before it is built. They don't help with files the game gets later (mods, downloads, user content) or with changing art while the game runs.
- Juju Adams' [AsepriteReader](https://github.com/JujuAdams/AsepriteReader) also reads the format in GML and draws frames, tags and slices. Have a look at it too. GMAseprite's aims are matching Aseprite's pixels in every blend mode and colour format, playing tags exactly as Aseprite does, GameMaker nine-slice sprites, colour swaps and live reload, all with the same tested results on every platform.

## Support

GMAseprite is free, also in games that you sell (see the licence). If it helps your game, you can support Kaguva Games
on Ko-fi: https://ko-fi.com/kaguva. Tips pay for new extensions and test devices. They are never required.

## Licence

Free for any purpose, also in games you sell, with one line in the credits: "Uses GMAseprite by Kaguva Games". See [LICENSE](LICENSE).

GMAseprite isn't made or endorsed by Igara Studio, the makers of Aseprite, or by YoYo Games. Aseprite is a program of its own. No part of it is in here: see [LICENSE-THIRD-PARTY.txt](LICENSE-THIRD-PARTY.txt).
