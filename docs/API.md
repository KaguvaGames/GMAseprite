# GMAseprite functions

Every function starts with `aseprite_`. Functions and fields whose names start with `__` are inner parts: don't call or change them.

## Loading

| Function | What it does |
|---|---|
| `aseprite_load(path, [options])` | Reads an `.aseprite` or `.ase` file. Gives back an AsepriteFile struct, or `undefined` (then `aseprite_error()` says why). |
| `aseprite_load_buffer(buffer, [options], [name])` | The same from a buffer (downloaded, packed, made by your tools). The buffer stays yours. |
| `aseprite_error()` | What went wrong in the last load, or `""`. |
| `aseprite_free(ase)` | Frees the file's buffers and stops watching it. Sprites you made from it stay yours: `sprite_delete` them. |

Load options, all optional:

- `origin: [x, y]` or `origin: "center"`: the origin of `aseprite_draw` and of the sprites made from the file.
- `pivot: "slice name"`: take the origin from that slice's pivot (Aseprite: Slice properties, Pivot).
- `live: true / false`: watch this file for changes. Default: whatever `aseprite_live()` was set to.

## The AsepriteFile struct

Read these fields; don't change them.

- `width`, `height`, `frame_count`, `depth` (32, 16 or 8), `color_mode` (`"rgba"`, `"grayscale"`, `"indexed"`).
- `frames[i]`: `{ duration (ms), user_data }`.
- `layers[i]`: `{ name, index, kind ("image", "group", "tilemap"), level, parent, visible, shown (visible, with every group above it visible), background, reference, blend, blend_name, opacity (0-255), tileset, uuid, user_data }`.
- `tags[i]`: `{ name, from, to, direction ("forward", "reverse", "pingpong", "pingpong_reverse"), repeats, color, alpha, user_data }`.
- `slices[i]`: `{ name, nine_slice, has_pivot, keys, user_data }`. Use `aseprite_slice()` for a slice in one frame.
- `palette[i]`: `{ color, alpha, red, green, blue, alpha_byte, name }` (the palette of frame 0).
- `transparent_index`, `tilesets`, `grid`, `pixel_ratio`, `compose_groups`, `external_files`, `user_data` (the sprite's own), `origin_x`, `origin_y`.
- `warnings`: things in the file that GMAseprite skipped (unknown chunks), as text.

| Function | What it gives back |
|---|---|
| `aseprite_layer(ase, name_or_index)` | A layer struct, or `undefined`. |
| `aseprite_tag(ase, name)` | A tag struct, or `undefined`. |
| `aseprite_frame_duration(ase, frame)` | Milliseconds. |
| `aseprite_cel(ase, layer, frame)` | `{ x, y, width, height, opacity, z_index, kind, user_data, ... }` of a cel (linked cels are followed), or `undefined`. |
| `aseprite_property(user_data, name, [default])` | A property from Aseprite's Properties window (on the sprite, a layer, a cel, a tag, a slice or a tile). Points are `{x, y}`, sizes `{width, height}`, rectangles `{x, y, width, height}`, lists arrays, maps structs. |
| `aseprite_palette_entry(ase, index, [frame])` | `[r, g, b, a]`. Palettes can change from frame to frame. |
| `aseprite_blend_name(mode)` | `"normal"`, `"multiply"`, ... `"divide"`. |

User data is `{ text, color, alpha, properties, extensions }`: `color` is a GameMaker colour with `alpha` from 0 to 1, `properties` holds the properties without an extension, and `extensions` holds those of each extension by its name.

## Pictures

| Function | What it does |
|---|---|
| `aseprite_sprite(ase, [options])` | Makes a GameMaker sprite of every frame, or of one tag's frames. It draws and collides like any sprite, and follows the file on live reload. |
| `aseprite_draw(ase, frame, x, y, [xscale], [yscale], [angle], [colour], [alpha])` | Draws a frame around the file's origin. The frames become a sprite the first time. |
| `aseprite_frame_buffer(ase, frame, [options])` | Draws a frame into a new RGBA buffer (`width * height * 4` bytes), exactly as Aseprite shows it. Free it with `buffer_delete`. |

Options of `aseprite_sprite` and `aseprite_frame_buffer`:

- `hide: ["Layer", ...]`: layers not to draw.
- `show: ["Layer", ...]`: layers to draw even though they are hidden in the file.
- `only: ["Layer", ...]`: draw only these layers. A group brings everything inside it.
- `palette: [...]`: another palette for an indexed file, as `[r, g, b, a]` entries, palette structs or colours. Use it for colour swaps.
- `compose_groups: true / false`: blend each group by itself first (Aseprite's "Compose groups" setting). Default: as the file says.
- `aseprite_sprite` only:
  - `tag: "name"` or `frames: [0, 2, 5]`: only these frames.
  - `origin`, `pivot`: as in the load options.
  - `precise: true`: a precise collision mask.

A GameMaker sprite has a single speed. It gets the speed of the first frame's duration. For each frame's own duration and for the tag directions, use a player.

## Players: tags as Aseprite plays them

```gml
player = aseprite_player(ase, "walk");               // Create
aseprite_player_step(player);                        // Step: delta_time is used
draw_sprite(spr, aseprite_player_frame(player), x, y);   // Draw (or aseprite_player_draw)
```

| Function | What it does |
|---|---|
| `aseprite_player(ase, [tag], [options])` | A player for a tag, or for every frame (`undefined`). |
| `aseprite_player_play(player, tag, [restart])` | Starts another tag. With `restart` false, a tag that is already playing goes on. |
| `aseprite_player_step(player, [ms])` | Moves on by `ms` milliseconds (default: `delta_time` times the speed). Gives back true when the frame changed. |
| `aseprite_player_frame(player)` | The file's frame to show now. |
| `aseprite_player_finished(player)` | True when the animation stopped by itself. |
| `aseprite_player_pause(player, paused)`, `aseprite_player_set_speed(player, speed)` | Pause, or play faster or slower. |
| `aseprite_player_draw(player, x, y, ...)` | Draws the player's frame, like `aseprite_draw`. |
| `aseprite_tag_frames(ase, tag, count, [options])` | The first `count` frames a tag plays, in order. |

Player options:

- `loop`: leave it out to follow the tag. A tag whose Repeat is empty plays forever, and one with Repeat N plays N times. `false` plays it once (a ping-pong goes there and back once). `true` plays it forever.
- `speed`: how fast it plays (1 = as in the file).
- `on_frame: function(player, frame)` and `on_finish: function(player)`: called when the frame changes and when the animation ends.

As in Aseprite, a ping-pong doesn't show its turning frame twice. With Repeat N, a ping-pong makes N one-way passes.

## Slices

| Function | What it does |
|---|---|
| `aseprite_slice(ase, name, [frame])` | `{ x, y, width, height, nine_slice, left, top, right, bottom, center, pivot_x, pivot_y, color, alpha, user_data }`, or `undefined` when the slice is missing or not in that frame. |
| `aseprite_slice_names(ase)` | Every slice's name. |
| `aseprite_slice_sprite(ase, name, [frame], [options])` | A sprite of the slice's part of the picture. A 9-slice gets GameMaker's nine-slice settings, so `draw_sprite_stretched` keeps the corners. A slice with a pivot gets it as its origin. Takes the options of `aseprite_sprite`. |
| `aseprite_draw_slice(ase, name, frame, x, y, w, h, [colour], [alpha])` | Draws a 9-slice stretched to `w` x `h` without making a sprite. |

## Live reload

| Function | What it does |
|---|---|
| `aseprite_live([enable], [folder])` | Watch the loaded files: when you save one in Aseprite, the running game reads it again. Gives back the folder it reads from, or `""` where live reload can't work (browsers, phones, consoles). |
| `aseprite_on_reload(ase, callback)` | Calls `callback(ase)` after each reload. |
| `aseprite_reload(ase, [path])` | Reads the file again now. |
| `aseprite_live_check()` | Checks the watched files now. Without it, they are checked four times a second. |

From GameMaker's IDE (Run or Debug), the default folder is your project's `datafiles` folder: edit the included file and save it. Elsewhere, give the folder where the files are. The AsepriteFile struct stays the same struct. Its sprites keep their numbers and get the new pictures, so instances that show them change at once. The GameMaker project needs "Disable file system sandbox" on for the platforms where you use it (Windows, macOS, Linux).
