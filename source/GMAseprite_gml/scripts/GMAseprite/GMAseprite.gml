// GMAseprite: Aseprite files (.aseprite, .ase) loaded while the game runs. Every function starts with aseprite_.
// Free, also in games you sell, with one line in the credits: "Uses GMAseprite by Kaguva Games". See LICENSE.
// GMAseprite isn't made or endorsed by Igara Studio, the makers of Aseprite, or by YoYo Games.

#macro ASEPRITE_VERSION "1.0.0"

/// @ignore Shared state.
function __aseprite_state() {
    static s = { error: "", watched: [], live: false, live_folder: undefined, timer: undefined, next_check: 0 };
    return s;
}

/// @ignore A new, empty AsepriteFile.
function __aseprite_new(path) {
    return {
        path: path, width: 0, height: 0, depth: 32, color_mode: "rgba", frame_count: 0, frames: [], layers: [], tags: [], slices: [],
        tilesets: [], palette: [], user_data: undefined, transparent_index: 0, grid: undefined, pixel_ratio: undefined,
        compose_groups: false, color_profile: "none", external_files: [], warnings: [], origin_x: 0, origin_y: 0,
        __cels: [], __palettes: [], __tilesets: {}, __external: {}, __flags: 0, __opacity_valid: true, __made: [], __cache: -1,
        __on_reload: [], __freed: false, __options: {}
    };
}

/// Loads an Aseprite file (.aseprite or .ase) from the game's included files, the save area, or any path the game may read.
/// Gives back an AsepriteFile struct, or undefined when the file can't be read (aseprite_error() says why).
/// options (all optional):
///   origin: [x, y] or "center"         the origin of aseprite_draw and of the sprites made from this file
///   pivot: "slice name"                 take the origin from that slice's pivot instead
///   live: true / false                  watch this file for changes (desktop); default: as aseprite_live() was set
/// @param {String} path
/// @param {Struct} [options]
/// @returns {Struct|Undefined}
function aseprite_load(path, options = {}) {
    var st = __aseprite_state(), b, ase, r;
    st.error = "";
    if (!file_exists(path)) {
        st.error = "no file " + path;
        return undefined;
    }
    b = buffer_load(path);
    if (b < 0 || !buffer_exists(b)) {
        st.error = "can't read " + path;
        return undefined;
    }
    ase = aseprite_load_buffer(b, options, path);
    buffer_delete(b);
    if (ase == undefined) return undefined;
    var live = options[$ "live"];
    if (live == undefined) live = st.live;
    if (live) __aseprite_watch(ase);
    return ase;
}

/// Reads an Aseprite file that is already in a buffer (for example from buffer_load_async or the network). The buffer stays yours.
/// @param {Id.Buffer} buffer
/// @param {Struct} [options]   as aseprite_load
/// @param {String} [name]      a name for messages
/// @returns {Struct|Undefined}
function aseprite_load_buffer(buffer, options = {}, name = "buffer") {
    var st = __aseprite_state(), ase = __aseprite_new(name), r;
    st.error = "";
    if (!buffer_exists(buffer)) {
        st.error = "the buffer doesn't exist";
        return undefined;
    }
    r = __aseprite_parse(buffer, ase);
    if (is_string(r)) {
        __aseprite_free_data(ase);
        st.error = name + ": " + r;
        return undefined;
    }
    ase.__options = options;
    __aseprite_set_origin(ase);
    return ase;
}

/// @ignore The origin from the load options.
function __aseprite_set_origin(ase) {
    var o = ase.__options, v = o[$ "origin"], p = o[$ "pivot"], s;
    ase.origin_x = 0;
    ase.origin_y = 0;
    if (is_array(v) && array_length(v) >= 2) {
        ase.origin_x = v[0];
        ase.origin_y = v[1];
    }
    else if (v == "center") {
        ase.origin_x = floor(ase.width / 2);
        ase.origin_y = floor(ase.height / 2);
    }
    if (is_string(p)) {
        s = aseprite_slice(ase, p, 0);
        if (s != undefined && s.pivot_x != undefined) {
            ase.origin_x = s.x + s.pivot_x;
            ase.origin_y = s.y + s.pivot_y;
        }
    }
}

/// What went wrong in the last aseprite_load or aseprite_load_buffer, or "" when nothing did.
/// @returns {String}
function aseprite_error() {
    return __aseprite_state().error;
}

/// Frees an AsepriteFile and stops watching it. Sprites you made from it with aseprite_sprite and aseprite_slice_sprite
/// stay yours: delete them with sprite_delete when you are done with them.
/// @param {Struct} ase
function aseprite_free(ase) {
    if (!is_struct(ase) || ase.__freed) return;
    __aseprite_unwatch(ase);
    __aseprite_free_data(ase);
    if (ase.__cache >= 0 && sprite_exists(ase.__cache)) sprite_delete(ase.__cache);
    ase.__cache = -1;
    ase.__made = [];
    ase.__freed = true;
}

/// @ignore Frees the pixels of a file (also when it is reloaded).
function __aseprite_free_data(ase) {
    var i, f, names;
    for (i = 0; i < array_length(ase.__cels); i++) {
        for (f = 0; f < array_length(ase.__cels[i]); f++) if (ase.__cels[i][f] != undefined) __aseprite_free_cel(ase.__cels[i][f]);
    }
    for (i = 0; i < array_length(ase.tilesets); i++) {
        if (ase.tilesets[i].pixels != undefined && buffer_exists(ase.tilesets[i].pixels)) buffer_delete(ase.tilesets[i].pixels);
        ase.tilesets[i].pixels = undefined;
    }
}

/// The name of an Aseprite blend mode number: "normal", "multiply", ..., "divide".
/// @param {Real} mode
/// @returns {String}
function aseprite_blend_name(mode) {
    static names = ["normal", "multiply", "screen", "overlay", "darken", "lighten", "color_dodge", "color_burn", "hard_light",
                    "soft_light", "difference", "exclusion", "hue", "saturation", "color", "luminosity", "addition", "subtract", "divide"];
    return (mode >= 0 && mode < array_length(names)) ? names[mode] : "unknown";
}

/// A layer by name (the first one with that name) or by index, or undefined.
/// Fields: name, index, kind ("image", "group", "tilemap"), parent (index or -1), level, visible, shown (visible with all its
/// groups), background, reference, blend, blend_name, opacity (0-255), tileset, uuid, user_data.
/// @param {Struct} ase
/// @param {String|Real} layer
/// @returns {Struct|Undefined}
function aseprite_layer(ase, layer) {
    var i;
    if (is_numeric(layer)) return (layer >= 0 && layer < array_length(ase.layers)) ? ase.layers[layer] : undefined;
    for (i = 0; i < array_length(ase.layers); i++) if (ase.layers[i].name == layer) return ase.layers[i];
    return undefined;
}

/// A tag by name, or undefined. Fields: name, from, to (frames), direction ("forward", "reverse", "pingpong",
/// "pingpong_reverse"), repeats (0 = not set: for ever in Aseprite's editor), color, alpha, user_data.
/// @param {Struct} ase
/// @param {String} name
/// @returns {Struct|Undefined}
function aseprite_tag(ase, name) {
    var i;
    for (i = 0; i < array_length(ase.tags); i++) if (ase.tags[i].name == name) return ase.tags[i];
    return undefined;
}

/// How long a frame shows, in milliseconds.
/// @param {Struct} ase
/// @param {Real} frame
/// @returns {Real}
function aseprite_frame_duration(ase, frame) {
    if (frame < 0 || frame >= ase.frame_count) return 0;
    return ase.frames[frame].duration;
}

/// The cel of a layer in a frame, or undefined when there is none. Linked cels give the cel they link to.
/// Fields: x, y, width, height, opacity (0-255), z_index, user_data, frame (the frame whose pixels it shows), tilemap (true for tiles).
/// @param {Struct} ase
/// @param {String|Real} layer
/// @param {Real} frame
/// @returns {Struct|Undefined}
function aseprite_cel(ase, layer, frame) {
    var ly = aseprite_layer(ase, layer), c, own;
    if (ly == undefined || frame < 0 || frame >= ase.frame_count) return undefined;
    own = ase.__cels[ly.index][frame];
    c = __aseprite_cel_at(ase, ly.index, frame);
    if (c == undefined) return undefined;
    return { x: c.x, y: c.y, width: c.kind == 3 ? c.width * __aseprite_tile_w(ase, ly) : c.width,
             height: c.kind == 3 ? c.height * __aseprite_tile_h(ase, ly) : c.height, opacity: c.opacity, z_index: own.z_index,
             user_data: own.user_data != undefined ? own.user_data : c.user_data, frame: c.frame, tilemap: c.kind == 3 };
}

/// @ignore Tile sizes of a tilemap layer.
function __aseprite_tile_w(ase, ly) {
    var ts = ase.__tilesets[$ string(ly.tileset)];
    return ts == undefined ? 0 : ts.tile_width;
}
function __aseprite_tile_h(ase, ly) {
    var ts = ase.__tilesets[$ string(ly.tileset)];
    return ts == undefined ? 0 : ts.tile_height;
}

/// @ignore The cel with pixels for a layer and frame, following links.
function __aseprite_cel_at(ase, li, f) {
    var c = ase.__cels[li][f], n = 0;
    while (c != undefined && c.kind == 1 && n <= ase.frame_count) {
        if (c.link < 0) return undefined;
        c = ase.__cels[li][c.link];
        n++;
    }
    if (c != undefined && c.kind == 1) return undefined;
    return c;
}

/// A property from user data (the properties a user gave in Aseprite), or `default` when it isn't there.
/// Use this rather than reading the struct yourself: browsers keep some names (such as "id") elsewhere.
/// @param {Struct|Undefined} user_data
/// @param {String} name
/// @param {Any} [default]
/// @returns {Any}
function aseprite_property(user_data, name, default_value = undefined) {
    var p, v;
    if (!is_struct(user_data)) return default_value;
    p = user_data[$ "properties"];
    if (!is_struct(p)) p = user_data;   // a properties struct itself, or a nested map
    v = p[$ name];
    if (is_undefined(v) && os_browser != browser_not_a_browser) v = p[$ "_" + name];
    return is_undefined(v) ? default_value : v;
}

/// The colour of a palette entry in a frame (palettes can change from one frame to the next), as [red, green, blue, alpha] 0-255.
/// @param {Struct} ase
/// @param {Real} index
/// @param {Real} [frame]
/// @returns {Array}
function aseprite_palette_entry(ase, index, frame = 0) {
    var p = ase.__palettes[clamp(frame, 0, max(0, ase.frame_count - 1))];
    if (p == undefined || index < 0 || index >= array_length(p)) return [0, 0, 0, 0];
    var e = p[index];
    return [e[0], e[1], e[2], e[3]];
}
