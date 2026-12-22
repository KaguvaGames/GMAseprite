// Reading .aseprite / .ase files into an AsepriteFile struct. Nothing here is needed from outside: see aseprite_load.
// Format: https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md
// Bit operators are avoided on numbers read from the file: in browsers they give 64-bit objects that break arithmetic.

/// @ignore Bit `b` (1, 2, 4, ...) of a whole number.
function __aseprite_bit(v, b) {
    return (floor(v / b) mod 2) == 1;
}

/// @ignore A text of `n` bytes (UTF-8) at the read position. The bytes are peeked and the position moved once: in browsers,
/// reading them one by one through a second buffer moved the position too far.
function __aseprite_text(b, n) {
    var at = buffer_tell(b), t, i, s;
    if (n <= 0) return "";
    if (at + n > buffer_get_size(b)) {
        buffer_seek(b, buffer_seek_start, buffer_get_size(b));
        return "";
    }
    t = buffer_create(n + 1, buffer_fixed, 1);
    for (i = 0; i < n; i++) buffer_poke(t, i, buffer_u8, buffer_peek(b, at + i, buffer_u8));
    buffer_poke(t, n, buffer_u8, 0);
    s = buffer_peek(t, 0, buffer_string);
    buffer_delete(t);
    buffer_seek(b, buffer_seek_start, at + n);
    return s;
}

/// @ignore A STRING: its length, then its bytes.
function __aseprite_string(b) {
    return __aseprite_text(b, buffer_read(b, buffer_u16));
}

/// @ignore A 64-bit whole number from two halves: a number when it fits a GML real exactly, else its digits as text.
function __aseprite_int64(lo, hi, signed) {
    var negative = signed && hi >= 2147483648, big, d, out, i, part, rest, carry, parts;
    if (negative) {
        // magnitude of a two's complement number
        lo = (4294967296 - lo) mod 4294967296;
        hi = 4294967295 - hi + (lo == 0 ? 1 : 0);
    }
    if (hi < 2097152) {   // below 2^53
        big = hi * 4294967296 + lo;
        return negative ? -big : big;
    }
    // digits by long division in parts of 10^7 (each step stays far below 2^53)
    parts = [floor(hi / 65536), hi mod 65536, floor(lo / 65536), lo mod 65536];
    out = "";
    for (i = 0; i < 4; i++) {
        if (parts[0] == 0 && parts[1] == 0 && parts[2] == 0 && parts[3] == 0) break;
        rest = 0;
        for (var k = 0; k < 4; k++) {
            part = rest * 65536 + parts[k];
            parts[k] = floor(part / 10000000);
            rest = part mod 10000000;
        }
        d = string(rest);
        if (parts[0] != 0 || parts[1] != 0 || parts[2] != 0 || parts[3] != 0) d = string_repeat("0", 7 - string_length(d)) + d;
        out = d + out;
    }
    return (negative ? "-" : "") + out;
}

/// @ignore Stores a field under a name that may come from a file. Browsers ignore some names (built-in variables such as "id"):
/// those are kept under "_" + name as well. aseprite_property reads both.
function __aseprite_keep(s, name, value) {
    if (name == "") name = "_";
    s[$ name] = value;
    if (os_browser == browser_not_a_browser || is_undefined(value)) return;
    if (is_undefined(s[$ name])) s[$ "_" + name] = value;
}

/// @ignore One property value of type `t`. `nest` limits nesting, as Aseprite does (128).
function __aseprite_value(b, t, nest, stop) {
    var n, i, et, v, lo, hi, x0, y0;
    if (buffer_tell(b) >= stop) return undefined;
    switch (t) {
        case 1: return buffer_read(b, buffer_u8) != 0;
        case 2: return buffer_read(b, buffer_s8);
        case 3: return buffer_read(b, buffer_u8);
        case 4: return buffer_read(b, buffer_s16);
        case 5: return buffer_read(b, buffer_u16);
        case 6: return __aseprite_s32(b);
        case 7: return __aseprite_u32(b);
        case 8:
        case 9:
            lo = __aseprite_u32(b);
            hi = __aseprite_u32(b);
            return __aseprite_int64(lo, hi, t == 8);
        case 10: return __aseprite_s32(b) / 65536;
        case 11: return buffer_read(b, buffer_f32);
        case 12: return buffer_read(b, buffer_f64);
        case 13: return __aseprite_string(b);
        case 14:
            x0 = __aseprite_s32(b);
            y0 = __aseprite_s32(b);
            return { x: x0, y: y0 };
        case 15:
            x0 = __aseprite_s32(b);
            y0 = __aseprite_s32(b);
            return { width: x0, height: y0 };
        case 16:
            x0 = __aseprite_s32(b);
            y0 = __aseprite_s32(b);
            lo = __aseprite_s32(b);
            hi = __aseprite_s32(b);
            return { x: x0, y: y0, width: lo, height: hi };
        case 17:
            n = __aseprite_u32(b);
            et = buffer_read(b, buffer_u16);
            v = [];
            if (nest >= 128) return v;
            for (i = 0; i < n && buffer_tell(b) < stop; i++) {
                array_push(v, __aseprite_value(b, et == 0 ? buffer_read(b, buffer_u16) : et, nest + 1, stop));
            }
            return v;
        case 18:
            n = __aseprite_u32(b);
            if (nest >= 128) return {};
            return __aseprite_map(b, n, nest + 1, stop);
        case 19:
            v = "";
            for (i = 0; i < 16; i++) {
                lo = buffer_read(b, buffer_u8);
                v += string_char_at("0123456789abcdef", floor(lo / 16) + 1) + string_char_at("0123456789abcdef", lo mod 16 + 1);
            }
            return v;
    }
    buffer_seek(b, buffer_seek_start, stop);   // a type this version doesn't know: the rest can't be read
    return undefined;
}

/// @ignore A properties map of `n` entries.
function __aseprite_map(b, n, nest, stop) {
    var m = {}, i, name, t;
    for (i = 0; i < n && buffer_tell(b) < stop; i++) {
        name = __aseprite_string(b);
        t = buffer_read(b, buffer_u16);
        __aseprite_keep(m, name, __aseprite_value(b, t, nest, stop));
    }
    return m;
}

/// @ignore Reads values in order. (GameMaker doesn't evaluate the values of a struct or array literal from left to right,
/// so buffer_read calls must never sit together inside one literal.)
function __aseprite_reads(b, types) {
    var n = array_length(types), out = array_create(n), i;
    for (i = 0; i < n; i++) {
        if (types[i] == buffer_u32) out[i] = __aseprite_u32(b);
        else if (types[i] == buffer_s32) out[i] = __aseprite_s32(b);
        else out[i] = buffer_read(b, types[i]);
    }
    return out;
}

/// @ignore A 32-bit whole number. In browsers, buffer_u32 gives a 64-bit object and comparisons with it fail for some values
/// (a palette entry 30 that was never written), so there it is read as two 16-bit halves. On the other platforms the halves
/// can't be used: hi * 65536 overflows as a 32-bit integer there.
function __aseprite_u32(b) {
    if (os_browser == browser_not_a_browser) return buffer_read(b, buffer_u32);
    var lo = buffer_read(b, buffer_u16);
    var hi = buffer_read(b, buffer_u16);
    return lo + hi * 65536;
}

/// @ignore A signed 32-bit whole number (see __aseprite_u32).
function __aseprite_s32(b) {
    if (os_browser == browser_not_a_browser) return buffer_read(b, buffer_s32);
    var v = __aseprite_u32(b);
    return v >= 2147483648 ? v - 4294967296 : v;
}

/// @ignore __aseprite_u32 at a position, without moving.
function __aseprite_peek_u32(b, at) {
    if (os_browser == browser_not_a_browser) return buffer_peek(b, at, buffer_u32);
    return buffer_peek(b, at, buffer_u16) + buffer_peek(b, at + 2, buffer_u16) * 65536;
}

/// @ignore A User Data chunk: { text, color, alpha, properties, extensions }.
function __aseprite_user_data(b, stop, ase) {
    var flags = __aseprite_u32(b), u = { text: undefined, color: undefined, alpha: undefined, properties: undefined, extensions: undefined };
    var r, g, bl, n, i, key, count, m, ext;
    if (__aseprite_bit(flags, 1)) u.text = __aseprite_string(b);
    if (__aseprite_bit(flags, 2)) {
        r = buffer_read(b, buffer_u8);
        g = buffer_read(b, buffer_u8);
        bl = buffer_read(b, buffer_u8);
        u.color = make_colour_rgb(r, g, bl);
        u.alpha = buffer_read(b, buffer_u8) / 255;
    }
    if (__aseprite_bit(flags, 4) && buffer_tell(b) + 8 <= stop) {
        __aseprite_u32(b);
        n = __aseprite_u32(b);
        for (i = 0; i < n && buffer_tell(b) + 8 <= stop; i++) {
            key = __aseprite_u32(b);
            count = __aseprite_u32(b);
            m = __aseprite_map(b, count, 0, stop);
            if (key == 0) {
                u.properties = m;
            }
            else {
                if (u.extensions == undefined) u.extensions = {};
                ext = ase.__external[$ string(key)];
                __aseprite_keep(u.extensions, is_undefined(ext) ? string(key) : ext, m);
            }
        }
    }
    return u;
}

/// @ignore Reads a whole file from a buffer. Gives back the AsepriteFile struct, or a text that says what is wrong.
function __aseprite_parse(b, ase) {
    var size = buffer_get_size(b), nframes, cdepth, flags, fspeed, ncolors, pos, f, fsize, n, old, dur, has_new, at, cs, ct, stop;
    var last_kind, last_obj, tag_ud, tileset_ud, palette, changed, i, k, v, fend, li, cel, bpp, w, h, r;
    if (size < 128) return "the file is too short to be an Aseprite file";
    buffer_seek(b, buffer_seek_start, 0);
    __aseprite_u32(b);
    if (buffer_read(b, buffer_u16) != 0xA5E0) return "this is not an Aseprite file";
    nframes = buffer_read(b, buffer_u16);
    ase.width = buffer_read(b, buffer_u16);
    ase.height = buffer_read(b, buffer_u16);
    cdepth = buffer_read(b, buffer_u16);
    if (cdepth != 32 && cdepth != 16 && cdepth != 8) return "colour depth " + string(cdepth) + " is not known";
    if (ase.width == 0 || ase.height == 0) return "the sprite has no size";
    flags = __aseprite_u32(b);
    fspeed = buffer_read(b, buffer_u16);
    __aseprite_u32(b);
    __aseprite_u32(b);
    ase.transparent_index = buffer_read(b, buffer_u8);
    buffer_seek(b, buffer_seek_relative, 3);
    ncolors = buffer_read(b, buffer_u16);
    r = __aseprite_reads(b, [buffer_u8, buffer_u8]);
    ase.pixel_ratio = { width: r[0], height: r[1] };
    if (ase.pixel_ratio.width == 0 || ase.pixel_ratio.height == 0) ase.pixel_ratio = { width: 1, height: 1 };
    r = __aseprite_reads(b, [buffer_s16, buffer_s16, buffer_u16, buffer_u16]);
    ase.grid = { x: r[0], y: r[1], width: r[2], height: r[3] };
    ase.depth = cdepth;
    ase.color_mode = cdepth == 32 ? "rgba" : (cdepth == 16 ? "grayscale" : "indexed");
    ase.__flags = flags;
    ase.__opacity_valid = __aseprite_bit(flags, 1);
    ase.compose_groups = __aseprite_bit(flags, 2);
    ase.frame_count = nframes;
    ase.frames = array_create(nframes);
    ase.__palettes = array_create(nframes, undefined);
    palette = [];
    if (cdepth == 8) {
        repeat (ncolors == 0 ? 256 : ncolors) array_push(palette, [0, 0, 0, 255]);
    }
    bpp = floor(cdepth / 8);
    pos = 128;
    for (f = 0; f < nframes; f++) {
        if (pos + 16 > size) return "the file ends in frame " + string(f);
        buffer_seek(b, buffer_seek_start, pos);
        fsize = __aseprite_u32(b);
        if (buffer_read(b, buffer_u16) != 0xF1FA) return "frame " + string(f) + " is damaged";
        old = buffer_read(b, buffer_u16);
        dur = buffer_read(b, buffer_u16);
        buffer_read(b, buffer_u16);
        n = __aseprite_u32(b);
        if (n == 0) n = old;
        fend = pos + fsize;
        if (fsize < 16 || fend > size) return "the file ends in frame " + string(f);
        ase.frames[f] = { duration: dur > 0 ? dur : fspeed, user_data: undefined };
        // a new palette chunk makes the old ones in the same frame count for nothing
        has_new = false;
        at = pos + 16;
        for (i = 0; i < n && at + 6 <= fend; i++) {
            cs = __aseprite_peek_u32(b, at);
            if (buffer_peek(b, at + 4, buffer_u16) == 0x2019) has_new = true;
            if (cs < 6) break;
            at += cs;
        }
        last_kind = "frame";
        last_obj = ase.frames[f];
        tag_ud = 0;
        tileset_ud = -1;
        changed = false;
        at = pos + 16;
        for (i = 0; i < n; i++) {
            if (at + 6 > fend) break;
            cs = __aseprite_peek_u32(b, at);
            ct = buffer_peek(b, at + 4, buffer_u16);
            stop = at + cs;
            if (cs < 6 || stop > fend) return "a chunk in frame " + string(f) + " is damaged";
            buffer_seek(b, buffer_seek_start, at + 6);
            switch (ct) {
                case 0x2019:   // palette
                    k = __aseprite_u32(b);
                    v = __aseprite_u32(b);
                    var last_i = __aseprite_u32(b);
                    buffer_seek(b, buffer_seek_relative, 8);
                    if (k > 65536) return "the palette is too large";
                    palette = __aseprite_copy_palette(palette, k);
                    var e = v;
                    repeat (max(0, last_i - v + 1)) {
                        if (buffer_tell(b) + 6 > stop) break;
                        var ef = buffer_read(b, buffer_u16);
                        var pent = __aseprite_reads(b, [buffer_u8, buffer_u8, buffer_u8, buffer_u8]);
                        array_push(pent, __aseprite_bit(ef, 1) ? __aseprite_string(b) : undefined);
                        if (e < k) palette[e] = pent;
                        e++;
                    }
                    changed = true;
                    last_kind = "sprite";
                    break;
                case 0x0004:
                case 0x0011:   // old palettes
                    if (has_new) break;
                    k = buffer_read(b, buffer_u16);
                    palette = __aseprite_copy_palette(palette, array_length(palette));
                    v = 0;
                    repeat (k) {
                        if (buffer_tell(b) + 2 > stop) break;
                        v += buffer_read(b, buffer_u8);
                        var count = buffer_read(b, buffer_u8);
                        if (count == 0) count = 256;
                        repeat (count) {
                            if (buffer_tell(b) + 3 > stop) break;
                            var cr = buffer_read(b, buffer_u8), cg = buffer_read(b, buffer_u8), cb = buffer_read(b, buffer_u8);
                            if (ct == 0x0011) {
                                cr = floor(min(cr, 63) * 255 / 63);
                                cg = floor(min(cg, 63) * 255 / 63);
                                cb = floor(min(cb, 63) * 255 / 63);
                            }
                            while (array_length(palette) <= v && v < 65536) array_push(palette, [0, 0, 0, 255]);
                            palette[v] = [cr, cg, cb, 255];
                            v++;
                        }
                    }
                    changed = true;
                    last_kind = "sprite";
                    break;
                case 0x2004:   // layer
                    var lf = buffer_read(b, buffer_u16), lk = buffer_read(b, buffer_u16), level = buffer_read(b, buffer_u16);
                    buffer_read(b, buffer_u16);
                    buffer_read(b, buffer_u16);
                    var lb = buffer_read(b, buffer_u16), lo = buffer_read(b, buffer_u8);
                    buffer_seek(b, buffer_seek_relative, 3);
                    var lyr = {
                        name: __aseprite_string(b), index: array_length(ase.layers), kind: lk == 1 ? "group" : (lk == 2 ? "tilemap" : "image"),
                        level: level, parent: -1, visible: __aseprite_bit(lf, 1), background: __aseprite_bit(lf, 8),
                        reference: __aseprite_bit(lf, 64), blend: lb, blend_name: aseprite_blend_name(lb), opacity: lo, tileset: -1,
                        uuid: undefined, user_data: undefined, shown: true
                    };
                    if (lk == 2) lyr.tileset = __aseprite_u32(b);
                    if (__aseprite_bit(flags, 4) && buffer_tell(b) + 16 <= stop) lyr.uuid = __aseprite_value(b, 19, 0, stop);
                    // what Aseprite itself uses: blend mode and opacity only for layers that are not the background (groups: flag 2)
                    if (lyr.background || (lk == 1 && !ase.compose_groups)) {
                        lyr.blend = 0;
                        lyr.blend_name = "normal";
                        lyr.opacity = 255;
                    }
                    if (!ase.__opacity_valid) lyr.opacity = 255;
                    array_push(ase.layers, lyr);
                    array_push(ase.__cels, array_create(nframes, undefined));
                    last_kind = "layer";
                    last_obj = lyr;
                    break;
                case 0x2005:   // cel
                    li = buffer_read(b, buffer_u16);
                    r = __aseprite_reads(b, [buffer_s16, buffer_s16, buffer_u8]);
                    cel = { x: r[0], y: r[1], opacity: r[2], kind: 0,
                            z_index: 0, width: 0, height: 0, pixels: undefined, link: -1, tiles: undefined, tile_bytes: 4, masks: undefined,
                            user_data: undefined, layer: li, frame: f };
                    cel.kind = buffer_read(b, buffer_u16);
                    cel.z_index = buffer_read(b, buffer_s16);
                    buffer_seek(b, buffer_seek_relative, 5);
                    if (cel.kind == 1) {
                        cel.link = buffer_read(b, buffer_u16);
                    }
                    else if (cel.kind == 0 || cel.kind == 2) {
                        w = buffer_read(b, buffer_u16);
                        h = buffer_read(b, buffer_u16);
                        cel.width = w;
                        cel.height = h;
                        if (w * h > 0) {
                            if (cel.kind == 0) {
                                if (buffer_tell(b) + w * h * bpp > stop) return "a cel in frame " + string(f) + " is too short";
                                r = buffer_create(w * h * bpp, buffer_fixed, 1);
                                buffer_copy(b, buffer_tell(b), w * h * bpp, r, 0);
                            }
                            else {
                                r = __aseprite_unzip(b, buffer_tell(b), stop - buffer_tell(b), w * h * bpp);
                                if (is_string(r)) return "a cel in frame " + string(f) + ": " + r;
                            }
                            cel.pixels = r;
                        }
                    }
                    else if (cel.kind == 3) {
                        w = buffer_read(b, buffer_u16);
                        h = buffer_read(b, buffer_u16);
                        var bits = buffer_read(b, buffer_u16);
                        cel.masks = __aseprite_reads(b, [buffer_u32, buffer_u32, buffer_u32, buffer_u32]);
                        buffer_seek(b, buffer_seek_relative, 10);
                        if (bits != 8 && bits != 16 && bits != 32) return "tiles of " + string(bits) + " bits are not known";
                        cel.width = w;
                        cel.height = h;
                        cel.tile_bytes = floor(bits / 8);
                        if (w * h > 0) {
                            r = __aseprite_unzip(b, buffer_tell(b), stop - buffer_tell(b), w * h * cel.tile_bytes);
                            if (is_string(r)) return "a tilemap in frame " + string(f) + ": " + r;
                            cel.tiles = r;
                        }
                    }
                    else {
                        break;   // a kind of cel this version doesn't know
                    }
                    if (li < array_length(ase.__cels)) {
                        if (ase.__cels[li][f] != undefined) __aseprite_free_cel(ase.__cels[li][f]);
                        ase.__cels[li][f] = cel;
                    }
                    last_kind = "cel";
                    last_obj = cel;
                    break;
                case 0x2006:   // cel extra: precise bounds, only for the editor
                    break;
                case 0x2007:   // colour profile
                    k = buffer_read(b, buffer_u16);
                    ase.color_profile = k == 0 ? "none" : (k == 1 ? "srgb" : "icc");
                    break;
                case 0x2008:   // external files
                    k = __aseprite_u32(b);
                    buffer_seek(b, buffer_seek_relative, 8);
                    repeat (k) {
                        if (buffer_tell(b) + 16 > stop) break;
                        var eid = __aseprite_u32(b), et = buffer_read(b, buffer_u8);
                        buffer_seek(b, buffer_seek_relative, 7);
                        var ename = __aseprite_string(b);
                        ase.__external[$ string(eid)] = ename;
                        array_push(ase.external_files, { file_id: eid, kind: et, name: ename });
                    }
                    break;
                case 0x2018:   // tags
                    k = buffer_read(b, buffer_u16);
                    buffer_seek(b, buffer_seek_relative, 8);
                    repeat (k) {
                        if (buffer_tell(b) + 19 > stop) break;
                        var t0 = buffer_read(b, buffer_u16), t1 = buffer_read(b, buffer_u16), td = buffer_read(b, buffer_u8), trep = buffer_read(b, buffer_u16);
                        buffer_seek(b, buffer_seek_relative, 6);
                        var tr = buffer_read(b, buffer_u8), tg = buffer_read(b, buffer_u8), tb = buffer_read(b, buffer_u8);
                        buffer_read(b, buffer_u8);
                        array_push(ase.tags, { name: __aseprite_string(b), from: min(t0, nframes - 1), to: min(max(t0, t1), nframes - 1),
                            direction: td == 1 ? "reverse" : (td == 2 ? "pingpong" : (td == 3 ? "pingpong_reverse" : "forward")),
                            repeats: trep, color: make_colour_rgb(tr, tg, tb), alpha: 1, user_data: undefined });
                    }
                    last_kind = "tags";
                    tag_ud = array_length(ase.tags) - k;
                    break;
                case 0x2020:   // user data of the last thing read
                    var u = __aseprite_user_data(b, stop, ase);
                    if (last_kind == "tags") {
                        if (tag_ud < array_length(ase.tags)) {
                            ase.tags[tag_ud].user_data = u;
                            if (u.color != undefined) {
                                ase.tags[tag_ud].color = u.color;
                                ase.tags[tag_ud].alpha = u.alpha;
                            }
                        }
                        tag_ud++;
                    }
                    else if (last_kind == "tileset") {
                        if (tileset_ud < 0) last_obj.user_data = u;
                        else if (tileset_ud < last_obj.count) last_obj.tile_user_data[tileset_ud] = u;
                        tileset_ud++;
                    }
                    else if (last_kind == "sprite") {
                        ase.user_data = u;
                    }
                    else if (last_kind == "frame") {
                        // Aseprite 1.3 writes the sprite's user data in the first frame even without a palette chunk before it
                        if (f == 0) ase.user_data = u; else last_obj.user_data = u;
                    }
                    else {
                        last_obj.user_data = u;
                    }
                    break;
                case 0x2022:   // slice
                    k = __aseprite_u32(b);
                    var sf = __aseprite_u32(b);
                    __aseprite_u32(b);
                    var sl = { name: __aseprite_string(b), nine_slice: __aseprite_bit(sf, 1), has_pivot: __aseprite_bit(sf, 2), keys: [], user_data: undefined };
                    repeat (k) {
                        if (buffer_tell(b) + 20 > stop) break;
                        r = __aseprite_reads(b, [buffer_u32, buffer_s32, buffer_s32, buffer_u32, buffer_u32]);
                        var key = { frame: r[0], x: r[1], y: r[2], width: r[3], height: r[4], center: undefined, pivot: undefined };
                        if (sl.nine_slice) {
                            r = __aseprite_reads(b, [buffer_s32, buffer_s32, buffer_u32, buffer_u32]);
                            key.center = { x: r[0], y: r[1], width: r[2], height: r[3] };
                        }
                        if (sl.has_pivot) {
                            r = __aseprite_reads(b, [buffer_s32, buffer_s32]);
                            key.pivot = { x: r[0], y: r[1] };
                        }
                        array_push(sl.keys, key);
                    }
                    array_push(ase.slices, sl);
                    last_kind = "slice";
                    last_obj = sl;
                    break;
                case 0x2023:   // tileset
                    r = __aseprite_reads(b, [buffer_u32, buffer_u32, buffer_u32, buffer_u16, buffer_u16, buffer_s16]);
                    var ts = { tileset_id: r[0], flags: r[1], count: r[2], tile_width: r[3], tile_height: r[4], base_index: r[5],
                               name: "", pixels: undefined, external: undefined, user_data: undefined, tile_user_data: [] };
                    buffer_seek(b, buffer_seek_relative, 14);
                    ts.name = __aseprite_string(b);
                    ts.tile_user_data = array_create(ts.count, undefined);
                    if (__aseprite_bit(ts.flags, 1)) {
                        var xf = __aseprite_u32(b);
                        var xid = __aseprite_u32(b);
                        ts.external = { file: ase.__external[$ string(xf)], tileset_id: xid };
                    }
                    if (__aseprite_bit(ts.flags, 2)) {
                        k = __aseprite_u32(b);
                        if (ts.count * ts.tile_width * ts.tile_height > 0) {
                            r = __aseprite_unzip(b, buffer_tell(b), min(k, stop - buffer_tell(b)), ts.count * ts.tile_width * ts.tile_height * bpp);
                            if (is_string(r)) return "tileset " + ts.name + ": " + r;
                            ts.pixels = r;
                        }
                    }
                    else {
                        array_push(ase.warnings, "tileset " + ts.name + " is in another file; its tiles are drawn empty");
                    }
                    ase.__tilesets[$ string(ts.tileset_id)] = ts;
                    array_push(ase.tilesets, ts);
                    last_kind = "tileset";
                    last_obj = ts;
                    tileset_ud = -1;
                    break;
            }
            at = stop;
        }
        if (changed || f == 0) ase.__palettes[f] = palette;
        else ase.__palettes[f] = ase.__palettes[f - 1];
        pos = fend;
    }
    // the palette of the first frame, as structs
    ase.palette = [];
    var p0 = nframes > 0 ? ase.__palettes[0] : palette;
    for (i = 0; i < array_length(p0); i++) {
        var pe = p0[i];
        array_push(ase.palette, { color: make_colour_rgb(pe[0], pe[1], pe[2]), alpha: pe[3] / 255, red: pe[0], green: pe[1], blue: pe[2], alpha_byte: pe[3],
                                  name: array_length(pe) > 4 ? pe[4] : undefined });
    }
    // groups: parents, and whether each layer is shown (its own and all its groups' visibility)
    var stack = [];
    for (i = 0; i < array_length(ase.layers); i++) {
        var ly = ase.layers[i];
        while (array_length(stack) > ly.level) array_pop(stack);
        ly.parent = array_length(stack) > 0 ? stack[array_length(stack) - 1] : -1;
        ly.shown = ly.visible && (ly.parent < 0 || ase.layers[ly.parent].shown);
        if (ly.kind == "group") {
            while (array_length(stack) < ly.level) array_push(stack, -1);
            array_push(stack, i);
        }
    }
    // links that point nowhere count as empty cels
    for (i = 0; i < array_length(ase.__cels); i++) {
        for (f = 0; f < nframes; f++) {
            cel = ase.__cels[i][f];
            if (cel != undefined && cel.kind == 1 && (cel.link < 0 || cel.link >= nframes)) cel.link = -1;
        }
    }
    return ase;
}

/// @ignore A palette of `n` entries copied from `p` (palettes are shared between frames until one changes).
function __aseprite_copy_palette(p, n) {
    var q = array_create(n), i;
    for (i = 0; i < n; i++) q[i] = i < array_length(p) ? p[i] : [0, 0, 0, 255];
    return q;
}

/// @ignore Frees a cel's buffers.
function __aseprite_free_cel(cel) {
    if (cel.pixels != undefined && buffer_exists(cel.pixels)) buffer_delete(cel.pixels);
    if (cel.tiles != undefined && buffer_exists(cel.tiles)) buffer_delete(cel.tiles);
    cel.pixels = undefined;
    cel.tiles = undefined;
}
