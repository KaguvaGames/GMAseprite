// Drawing frames the way Aseprite does: its blend modes in whole numbers, layer and cel opacity, groups, z-index, tilemaps,
// indexed and greyscale colour. The results are RGBA buffers, GameMaker sprites, or drawing straight to the screen.

/// @ignore x * y / 255 rounded, as Aseprite (pixman's MUL_UN8) does it; right for negative x too.
function __aseprite_mul(a, b) {
    var t = a * b + 128;
    return floor((floor(t / 256) + t) / 256);
}

/// @ignore Whole-number division that drops the fraction towards 0, as C does. b > 0.
function __aseprite_tdiv(a, b) {
    return a >= 0 ? floor(a / b) : -(floor((-a) / b));
}

/// @ignore Aseprite's "normal" blending of source (sr, sg, sb, sa) with opacity op over backdrop (dr, dg, db, da). Result in o.
function __aseprite_normal(o, dr, dg, db, da, sr, sg, sb, sa, op) {
    var t, ra;
    if (da == 0) {
        t = sa * op + 128;
        o[0] = sr; o[1] = sg; o[2] = sb; o[3] = floor(((floor(t / 256)) + t) / 256);
        return;
    }
    if (sa == 0) {
        o[0] = dr; o[1] = dg; o[2] = db; o[3] = da;
        return;
    }
    t = sa * op + 128;
    sa = floor(((floor(t / 256)) + t) / 256);
    t = da * sa + 128;
    ra = sa + da - (floor(((floor(t / 256)) + t) / 256));
    o[0] = dr + __aseprite_tdiv((sr - dr) * sa, ra);
    o[1] = dg + __aseprite_tdiv((sg - dg) * sa, ra);
    o[2] = db + __aseprite_tdiv((sb - db) * sa, ra);
    o[3] = ra;
}

/// @ignore Aseprite's "merge": from backdrop towards source by op. Result in o.
function __aseprite_merge(o, br, bg, bb, ba, sr, sg, sb, sa, op) {
    var ra;
    if (ba == 0) {
        o[0] = sr; o[1] = sg; o[2] = sb;
    }
    else if (sa == 0) {
        o[0] = br; o[1] = bg; o[2] = bb;
    }
    else {
        o[0] = br + __aseprite_mul(sr - br, op);
        o[1] = bg + __aseprite_mul(sg - bg, op);
        o[2] = bb + __aseprite_mul(sb - bb, op);
    }
    ra = ba + __aseprite_mul(sa - ba, op);
    if (ra == 0) {
        o[0] = 0; o[1] = 0; o[2] = 0;
    }
    o[3] = ra;
}

/// @ignore One channel of a separable blend mode.
function __aseprite_channel(mode, b, s) {
    var t;
    switch (mode) {
        case 1: return __aseprite_mul(b, s);
        case 2: return b + s - __aseprite_mul(b, s);
        case 3:   // overlay = hard light with the two swapped
            if (b < 128) return __aseprite_mul(s, b * 2);
            t = b * 2 - 255;
            return s + t - __aseprite_mul(s, t);
        case 4: return min(b, s);
        case 5: return max(b, s);
        case 6:
            if (b == 0) return 0;
            s = 255 - s;
            if (b >= s) return 255;
            return floor((b * 255 + floor(s / 2)) / s);
        case 7:
            if (b == 255) return 255;
            b = 255 - b;
            if (b >= s) return 0;
            return 255 - floor((b * 255 + floor(s / 2)) / s);
        case 8:
            if (s < 128) return __aseprite_mul(b, s * 2);
            t = s * 2 - 255;
            return b + t - __aseprite_mul(b, t);
        case 9:
            var fb = b / 255.0, fs = s / 255.0, d, r;
            if (fb <= 0.25) d = ((16 * fb - 12) * fb + 4) * fb; else d = sqrt(fb);
            if (fs <= 0.5) r = fb - (1.0 - 2.0 * fs) * fb * (1.0 - fb); else r = fb + (2.0 * fs - 1.0) * (d - fb);
            return floor(r * 255 + 0.5);
        case 10: return abs(b - s);
        case 11:
            t = __aseprite_mul(b, s);
            return b + s - 2 * t;
        case 16: return min(b + s, 255);
        case 17: return max(b - s, 0);
        case 18:
            if (b == 0) return 0;
            if (b >= s) return 255;
            return floor((b * 255 + floor(s / 2)) / s);
    }
    return s;
}

/// @ignore Hue, saturation, color and luminosity (the non-separable modes), in doubles like Aseprite. Result in o[0..2].
function __aseprite_hsl(o, mode, br, bg, bb, sr, sg, sb) {
    var r, g, b, l, s, mn, mx, rg, d, n, xm;
    var b0 = br / 255.0, b1 = bg / 255.0, b2 = bb / 255.0, s0 = sr / 255.0, s1 = sg / 255.0, s2 = sb / 255.0;
    if (mode == 12) {         // hue: source's hue, backdrop's saturation and luminosity
        s = max(b0, max(b1, b2)) - min(b0, min(b1, b2));
        l = 0.3 * b0 + 0.59 * b1 + 0.11 * b2;
        r = s0; g = s1; b = s2;
    }
    else if (mode == 13) {    // saturation
        s = max(s0, max(s1, s2)) - min(s0, min(s1, s2));
        l = 0.3 * b0 + 0.59 * b1 + 0.11 * b2;
        r = b0; g = b1; b = b2;
    }
    else if (mode == 14) {    // color
        l = 0.3 * b0 + 0.59 * b1 + 0.11 * b2;
        r = s0; g = s1; b = s2;
    }
    else {                    // luminosity
        l = 0.3 * s0 + 0.59 * s1 + 0.11 * s2;
        r = b0; g = b1; b = b2;
    }
    if (mode == 12 || mode == 13) {
        mn = min(min(r, g), b);
        mx = max(max(r, g), b);
        rg = mx - mn;
        // GML compares with a tolerance of 0.00001: scale far up to test the sign exactly
        if (sign(rg) > 0) {
            r = ((r - mn) * s) / rg;
            g = ((g - mn) * s) / rg;
            b = ((b - mn) * s) / rg;
        }
        else {
            r = 0.0; g = 0.0; b = 0.0;
        }
    }
    d = l - (0.3 * r + 0.59 * g + 0.11 * b);
    r += d; g += d; b += d;
    l = 0.3 * r + 0.59 * g + 0.11 * b;
    n = min(r, min(g, b));
    xm = max(r, max(g, b));
    if (sign(n) < 0) {
        r = l + (((r - l) * l) / (l - n));
        g = l + (((g - l) * l) / (l - n));
        b = l + (((b - l) * l) / (l - n));
    }
    if (sign(xm - 1) > 0) {
        r = l + (((r - l) * (1 - l)) / (xm - l));
        g = l + (((g - l) * (1 - l)) / (xm - l));
        b = l + (((b - l) * (1 - l)) / (xm - l));
    }
    o[0] = __aseprite_trunc(255.0 * r);
    o[1] = __aseprite_trunc(255.0 * g);
    o[2] = __aseprite_trunc(255.0 * b);
}

/// @ignore int() in C: drops the fraction towards 0.
function __aseprite_trunc(v) {
    return sign(v) >= 0 ? floor(v) : -floor(-v);
}

/// @ignore Any blend mode but normal over a backdrop with some alpha: Aseprite's "new blending". Result in o.
function __aseprite_blend(o, mode, dr, dg, db, da, sr, sg, sb, sa, op) {
    static c = [0, 0, 0, 0];
    static mixed = [0, 0, 0, 0];
    static n = [0, 0, 0, 0];
    static m = [0, 0, 0, 0];
    var cr, cg, cb;
    if (mode >= 12 && mode <= 15) {
        __aseprite_hsl(c, mode, dr, dg, db, sr, sg, sb);
        cr = c[0]; cg = c[1]; cb = c[2];
    }
    else {
        cr = __aseprite_channel(mode, dr, sr);
        cg = __aseprite_channel(mode, dg, sg);
        cb = __aseprite_channel(mode, db, sb);
    }
    __aseprite_normal(mixed, dr, dg, db, da, cr, cg, cb, sa, op);
    __aseprite_normal(n, dr, dg, db, da, sr, sg, sb, sa, op);
    __aseprite_merge(m, n[0], n[1], n[2], n[3], mixed[0], mixed[1], mixed[2], mixed[3], da);
    __aseprite_merge(o, m[0], m[1], m[2], m[3], mixed[0], mixed[1], mixed[2], mixed[3], __aseprite_mul(da, __aseprite_mul(sa, op)));
}

/// @ignore Draws an image (in the file's colour format) into an RGBA canvas of W x H.
/// src/off: the pixels; sw, sh: their size; dx, dy: where they go; fmt: 4 RGBA, 2 greyscale, 1 indexed; pal: flat palette
/// [r, g, b, a, r, g, b, a, ...]; mask: the index that is skipped (indexed); op: opacity; mode: blend mode; xf, yf, df: tile flips.
function __aseprite_blit(dst, W, H, src, off, sw, sh, dx, dy, fmt, pal, mask, op, mode, xf, yf, df) {
    static o = [0, 0, 0, 0];
    var x0 = max(0, -dx), y0 = max(0, -dy), x1 = min(sw, W - dx), y1 = min(sh, H - dy), px, py, si, di, v, sr, sg, sb, sa, dr, dg, db, da;
    var t, ra, plen = array_length(pal), sx, sy, flips = xf || yf || df, k;
    if (x0 >= x1 || y0 >= y1) return;
    for (py = y0; py < y1; py++) {
        di = ((dy + py) * W + dx + x0) * 4;
        for (px = x0; px < x1; px++) {
            if (flips) {
                sx = xf ? sw - 1 - px : px;
                sy = yf ? sh - 1 - py : py;
                if (df) { k = sx; sx = sy; sy = k; }
                si = sy * sw + sx;
            }
            else {
                si = py * sw + px;
            }
            // the source pixel; Aseprite skips its "mask colour": 0 for RGBA and greyscale, the transparent index for indexed
            if (fmt == 4) {
                v = buffer_peek(src, off + si * 4, buffer_u32);
                if (v == 0) { di += 4; continue; }
                // exact divisions with operators: GML's div cuts numbers to 32 bits in browsers, and floor() is slow in the VM
                sr = v mod 256; v = (v - sr) / 256;
                sg = v mod 256; v = (v - sg) / 256;
                sb = v mod 256; sa = (v - sb) / 256;
            }
            else if (fmt == 2) {
                v = buffer_peek(src, off + si * 2, buffer_u16);
                if (v == 0) { di += 4; continue; }
                sr = v mod 256;
                sg = sr; sb = sr;
                sa = (v - sr) / 256;
            }
            else {
                v = buffer_peek(src, off + si, buffer_u8);
                if (v == mask) { di += 4; continue; }
                k = v * 4;
                if (k + 3 < plen) { sr = pal[k]; sg = pal[k + 1]; sb = pal[k + 2]; sa = pal[k + 3]; }
                else { sr = 0; sg = 0; sb = 0; sa = 0; }
            }
            v = buffer_peek(dst, di, buffer_u32);
            dr = v mod 256; v = (v - dr) / 256;
            dg = v mod 256; v = (v - dg) / 256;
            db = v mod 256; da = (v - db) / 256;
            if (mode == 0 || da == 0) {
                // normal, written out here because it is by far the most common
                if (da == 0) {
                    // MUL_UN8 for numbers >= 0: t = a * b + 128; ((t >> 8) + t) >> 8
                    t = sa * op + 128;
                    t += (t - t mod 256) / 256;
                    sa = (t - t mod 256) / 256;
                    buffer_poke(dst, di, buffer_u32, sr + sg * 256 + sb * 65536 + sa * 16777216);
                }
                else if (sa != 0) {
                    if (sa == 255 && op == 255) {
                        buffer_poke(dst, di, buffer_u32, sr + sg * 256 + sb * 65536 + 4278190080);
                    }
                    else {
                        t = sa * op + 128;
                        t += (t - t mod 256) / 256;
                        sa = (t - t mod 256) / 256;
                        t = da * sa + 128;
                        t += (t - t mod 256) / 256;
                        ra = sa + da - (t - t mod 256) / 256;
                        // C's division, which drops the fraction towards 0 (mod keeps the sign of the first number)
                        t = (sr - dr) * sa; dr += (t - t mod ra) / ra;
                        t = (sg - dg) * sa; dg += (t - t mod ra) / ra;
                        t = (sb - db) * sa; db += (t - t mod ra) / ra;
                        buffer_poke(dst, di, buffer_u32, dr + dg * 256 + db * 65536 + ra * 16777216);
                    }
                }
            }
            else {
                __aseprite_blend(o, mode, dr, dg, db, da, sr, sg, sb, sa, op);
                buffer_poke(dst, di, buffer_u32, o[0] + o[1] * 256 + o[2] * 65536 + o[3] * 16777216);
            }
            di += 4;
        }
    }
}

/// @ignore Which layers are drawn: an array of true/false for every layer, from the file and the options hide, show, only.
function __aseprite_visible(ase, options) {
    var n = array_length(ase.layers), own = array_create(n, false), out = array_create(n, false), i, j, hide, show, only, named, ly, p, any;
    hide = options[$ "hide"];
    show = options[$ "show"];
    only = options[$ "only"];
    for (i = 0; i < n; i++) {
        ly = ase.layers[i];
        own[i] = ly.visible && !ly.reference;
        if (is_array(show) && array_contains(show, ly.name)) own[i] = true;
        if (is_array(hide) && array_contains(hide, ly.name)) own[i] = false;
    }
    if (is_array(only)) {
        // a named layer is drawn even if hidden in the file, with everything inside it (as the file has it) and the groups around it
        named = array_create(n, false);
        for (i = 0; i < n; i++) {
            if (!array_contains(only, ase.layers[i].name)) continue;
            named[i] = true;
            own[i] = !(is_array(hide) && array_contains(hide, ase.layers[i].name));
        }
        for (i = 0; i < n; i++) {
            any = named[i];
            p = ase.layers[i].parent;
            while (!any && p >= 0) { if (named[p]) any = true; p = ase.layers[p].parent; }
            if (!any) {
                // a group around a named layer
                if (ase.layers[i].kind == "group") {
                    for (j = i + 1; j < n && !any; j++) {
                        if (!named[j]) continue;
                        p = ase.layers[j].parent;
                        while (p >= 0 && !any) { if (p == i) any = true; p = ase.layers[p].parent; }
                    }
                    if (any) own[i] = true;
                }
                if (!any) own[i] = false;
            }
        }
    }
    for (i = 0; i < n; i++) {
        p = ase.layers[i].parent;
        out[i] = own[i] && (p < 0 || out[p]);
    }
    return out;
}

/// @ignore Layers in the order Aseprite draws them in a frame: each layer's place plus its cel's z-index.
/// Groups are opened unless they are drawn on their own (compose).
function __aseprite_plan(ase, parent, f, compose, vis) {
    var items = [], order = 0, i, n = array_length(ase.layers), stack = [], li, c, z, hasz = false, a, b, k, j;
    // the layers right inside `parent` (or all of them when groups are opened), bottom to top
    for (i = 0; i < n; i++) {
        li = i;
        var ly = ase.layers[i];
        // is it inside `parent`?
        var p = ly.parent, inside = parent < 0, direct = ly.parent == parent;
        while (!inside && p >= 0) { if (p == parent) inside = true; p = ase.layers[p].parent; }
        if (!inside) continue;
        if (!compose) {
            order++;
            if (ly.kind == "group") continue;
        }
        else {
            if (!direct) continue;
            order++;
        }
        c = ase.__cels[li][f];
        z = c == undefined ? 0 : c.z_index;
        if (z != 0) hasz = true;
        array_push(items, [order + z, z, li]);
    }
    if (hasz) {
        // a small insertion sort by (order + z, z)
        for (i = 1; i < array_length(items); i++) {
            k = items[i];
            j = i - 1;
            while (j >= 0 && (items[j][0] > k[0] || (items[j][0] == k[0] && items[j][1] > k[1]))) {
                items[j + 1] = items[j];
                j--;
            }
            items[j + 1] = k;
        }
    }
    var out = [];
    for (i = 0; i < array_length(items); i++) if (vis[items[i][2]]) array_push(out, items[i][2]);
    return out;
}

/// @ignore The palette of a frame, flat [r, g, b, a, ...], or the options' own palette.
function __aseprite_flat_palette(ase, f, options) {
    var p = options[$ "palette"], out, i, e;
    if (!is_array(p)) p = ase.__palettes[f];
    if (p == undefined) return [];
    out = array_create(array_length(p) * 4, 0);
    for (i = 0; i < array_length(p); i++) {
        e = p[i];
        if (is_array(e)) {
            out[i * 4] = e[0]; out[i * 4 + 1] = e[1]; out[i * 4 + 2] = e[2]; out[i * 4 + 3] = array_length(e) > 3 ? e[3] : 255;
        }
        else if (is_struct(e)) {
            out[i * 4] = e.red; out[i * 4 + 1] = e.green; out[i * 4 + 2] = e.blue; out[i * 4 + 3] = e.alpha_byte;
        }
        else {   // a GameMaker colour
            out[i * 4] = colour_get_red(e); out[i * 4 + 1] = colour_get_green(e); out[i * 4 + 2] = colour_get_blue(e); out[i * 4 + 3] = 255;
        }
    }
    return out;
}

/// @ignore Draws the layers inside `parent` of frame f into canvas.
function __aseprite_draw_layers(ase, canvas, parent, f, compose, vis, pal) {
    var list = __aseprite_plan(ase, parent, f, compose, vis), i, li, ly, c, op, fmt = floor(ase.depth / 8), sub, W = ase.width, H = ase.height;
    var k, ts, tw, th, u, v, t, ti, idm, tsz, mask = ase.color_mode == "indexed" ? ase.transparent_index : -1;
    for (i = 0; i < array_length(list); i++) {
        li = list[i];
        ly = ase.layers[li];
        if (ly.kind == "group") {
            sub = buffer_create(W * H * 4, buffer_fixed, 1);
            buffer_fill(sub, 0, buffer_u32, 0, W * H * 4);
            __aseprite_draw_layers(ase, sub, li, f, compose, vis, pal);
            __aseprite_blit(canvas, W, H, sub, 0, W, H, 0, 0, 4, pal, -1, ly.opacity, ly.blend, false, false, false);
            buffer_delete(sub);
            continue;
        }
        c = __aseprite_cel_at(ase, li, f);
        if (c == undefined) continue;
        op = __aseprite_mul(c.opacity, ly.opacity);
        if (c.kind == 3) {
            ts = ase.__tilesets[$ string(ly.tileset)];
            if (ts == undefined || ts.pixels == undefined || c.tiles == undefined) continue;
            tw = ts.tile_width;
            th = ts.tile_height;
            tsz = tw * th * (floor(ase.depth / 8));
            idm = c.masks[0] + 1;   // the id mask is 2^n - 1
            for (v = 0; v < c.height; v++) {
                for (u = 0; u < c.width; u++) {
                    k = (v * c.width + u) * c.tile_bytes;
                    t = c.tile_bytes == 4 ? __aseprite_peek_u32(c.tiles, k) : (c.tile_bytes == 2 ? buffer_peek(c.tiles, k, buffer_u16) : buffer_peek(c.tiles, k, buffer_u8));
                    if (t == 0) continue;
                    ti = t mod idm;
                    if (ti >= ts.count) continue;
                    __aseprite_blit(canvas, W, H, ts.pixels, ti * tsz, tw, th, c.x + u * tw, c.y + v * th, fmt, pal, mask, op, ly.blend,
                                    __aseprite_bit(t, c.masks[1]), __aseprite_bit(t, c.masks[2]), __aseprite_bit(t, c.masks[3]));
                }
            }
            continue;
        }
        if (c.pixels == undefined) continue;
        __aseprite_blit(canvas, W, H, c.pixels, 0, c.width, c.height, c.x, c.y, fmt, pal, mask, op, ly.blend, false, false, false);
    }
}

/// Draws a frame into a new RGBA buffer (width * height * 4 bytes, red first), exactly as Aseprite shows it.
/// options (all optional):
///   hide: ["layer", ...]     layers not to draw
///   show: ["layer", ...]     layers to draw even though they are hidden in the file
///   only: ["layer", ...]     draw only these layers (and what is inside these groups)
///   palette: [...]           another palette for indexed files: entries [r, g, b, a], palette structs or colours
///   compose_groups: bool     draw each group on its own first (default: as the file says)
/// Free the buffer with buffer_delete.
/// @param {Struct} ase
/// @param {Real} frame
/// @param {Struct} [options]
/// @returns {Id.Buffer}
function aseprite_frame_buffer(ase, frame, options = {}) {
    var W = ase.width, H = ase.height, canvas = buffer_create(W * H * 4, buffer_fixed, 1), f = clamp(frame, 0, max(0, ase.frame_count - 1));
    var pal = __aseprite_flat_palette(ase, f, options), vis = __aseprite_visible(ase, options), compose = options[$ "compose_groups"], i, bg = 0, k;
    if (compose == undefined) compose = ase.compose_groups;
    // indexed files with a visible background start from the colour of the transparent index
    if (ase.color_mode == "indexed") {
        for (i = 0; i < array_length(ase.layers); i++) {
            if (ase.layers[i].background && vis[i]) {
                k = ase.transparent_index * 4;
                if (k + 3 < array_length(pal)) bg = pal[k] + pal[k + 1] * 256 + pal[k + 2] * 65536 + pal[k + 3] * 16777216;
            }
        }
    }
    buffer_fill(canvas, 0, buffer_u32, bg, W * H * 4);
    if (ase.frame_count > 0) __aseprite_draw_layers(ase, canvas, -1, f, compose, vis, pal);
    return canvas;
}

/// @ignore Frames chosen by the options: tag, frames, or all.
function __aseprite_frames_of(ase, options) {
    var list = options[$ "frames"], tag = options[$ "tag"], t, i;
    if (is_array(list)) return list;
    list = [];
    if (is_string(tag)) {
        t = aseprite_tag(ase, tag);
        if (t != undefined) {
            for (i = t.from; i <= t.to; i++) array_push(list, i);
            return list;
        }
    }
    for (i = 0; i < ase.frame_count; i++) array_push(list, i);
    return list;
}

/// @ignore A sprite of the frames, or of a part of each frame (rect [x, y, w, h]).
function __aseprite_make_sprite(ase, options, rect, ox, oy) {
    var frames = __aseprite_frames_of(ase, options), W = ase.width, H = ase.height, surf, spr = -1, i, buf;
    if (array_length(frames) == 0) return -1;
    var rx = rect[0], ry = rect[1], rw = rect[2], rh = rect[3];
    surf = surface_create(W, H);
    for (i = 0; i < array_length(frames); i++) {
        buf = aseprite_frame_buffer(ase, frames[i], options);
        buffer_set_surface(buf, surf, 0);
        buffer_delete(buf);
        if (spr < 0) spr = sprite_create_from_surface(surf, rx, ry, rw, rh, false, false, ox, oy);
        else sprite_add_from_surface(spr, surf, rx, ry, rw, rh, false, false);
    }
    surface_free(surf);
    // GameMaker sprites have one speed: the first frame's
    var d = aseprite_frame_duration(ase, frames[0]);
    sprite_set_speed(spr, d > 0 ? 1000 / d : 10, spritespeed_framespersecond);
    if (options[$ "precise"] == true) sprite_collision_mask(spr, false, bboxmode_automatic, 0, 0, 0, 0, bboxkind_precise, 0);
    return spr;
}

/// Makes a GameMaker sprite from the file: every frame, or the frames of a tag. It is drawn and collides like any sprite.
/// It follows the file when live reload sees a change (the same sprite index gets the new pictures).
/// options: as aseprite_frame_buffer, and
///   tag: "name"             only the frames of this tag
///   frames: [0, 2, 5]       only these frames
///   origin: [x, y] or "center", pivot: "slice name"    (default: the file's origin from aseprite_load)
///   precise: true           a precise collision mask
/// GameMaker sprites have a single speed: use aseprite_player for each frame's own duration and for tag directions.
/// @param {Struct} ase
/// @param {Struct} [options]
/// @returns {Asset.GMSprite}
function aseprite_sprite(ase, options = {}) {
    var spr = __aseprite_sprite_now(ase, options);
    if (spr >= 0) array_push(ase.__made, { sprite: spr, options: options, slice: undefined, frame: 0 });
    return spr;
}

/// @ignore Makes the sprite (without remembering it for live reload).
function __aseprite_sprite_now(ase, options) {
    var ox = ase.origin_x, oy = ase.origin_y, o = options[$ "origin"], p = options[$ "pivot"], s;
    if (is_array(o)) { ox = o[0]; oy = o[1]; }
    else if (o == "center") { ox = floor(ase.width / 2); oy = floor(ase.height / 2); }
    if (is_string(p)) {
        s = aseprite_slice(ase, p, 0);
        if (s != undefined && s.pivot_x != undefined) { ox = s.x + s.pivot_x; oy = s.y + s.pivot_y; }
    }
    return __aseprite_make_sprite(ase, options, [0, 0, ase.width, ase.height], ox, oy);
}

/// @ignore The sprite aseprite_draw uses: all frames, the file's origin.
function __aseprite_cache(ase) {
    if (ase.__cache < 0 || !sprite_exists(ase.__cache)) ase.__cache = __aseprite_make_sprite(ase, {}, [0, 0, ase.width, ase.height], ase.origin_x, ase.origin_y);
    return ase.__cache;
}

/// Draws a frame of the file at x, y, around the file's origin (see aseprite_load's options). The frames are made into a
/// sprite the first time.
/// @param {Struct} ase
/// @param {Real} frame
/// @param {Real} x
/// @param {Real} y
/// @param {Real} [xscale]
/// @param {Real} [yscale]
/// @param {Real} [angle]
/// @param {Constant.Color} [colour]
/// @param {Real} [alpha]
function aseprite_draw(ase, frame, x, y, xscale = 1, yscale = 1, angle = 0, colour = c_white, alpha = 1) {
    var spr = __aseprite_cache(ase);
    if (spr >= 0) draw_sprite_ext(spr, frame, x, y, xscale, yscale, angle, colour, alpha);
}
