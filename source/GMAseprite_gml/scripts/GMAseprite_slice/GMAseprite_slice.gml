// Slices: named rectangles of a file, with 9-slice centres and pivots, that can change from frame to frame.

/// A slice as it is in a frame, or undefined when there is no slice with that name or it is hidden in that frame.
/// Fields: name, x, y, width, height (in the sprite), nine_slice (true when it has a centre), left, top, right, bottom (the
/// border sizes of a 9-slice), center ({x, y, width, height} inside the slice, or undefined), pivot_x, pivot_y (from the
/// slice's corner, or undefined), color, alpha, user_data.
/// @param {Struct} ase
/// @param {String} name
/// @param {Real} [frame]
/// @returns {Struct|Undefined}
function aseprite_slice(ase, name, frame = 0) {
    var i, j, s = undefined, k = undefined, c;
    for (i = 0; i < array_length(ase.slices); i++) if (ase.slices[i].name == name) { s = ase.slices[i]; break; }
    if (s == undefined) return undefined;
    // a key holds from its frame until the next key
    for (j = 0; j < array_length(s.keys); j++) if (s.keys[j].frame <= frame && (k == undefined || s.keys[j].frame >= k.frame)) k = s.keys[j];
    if (k == undefined || k.width == 0 || k.height == 0) return undefined;
    var out = { name: s.name, x: k.x, y: k.y, width: k.width, height: k.height, nine_slice: k.center != undefined, center: undefined,
                left: 0, top: 0, right: 0, bottom: 0, pivot_x: undefined, pivot_y: undefined, color: undefined, alpha: undefined, user_data: s.user_data };
    if (k.center != undefined) {
        c = k.center;
        out.center = { x: c.x, y: c.y, width: c.width, height: c.height };
        out.left = c.x;
        out.top = c.y;
        out.right = k.width - c.x - c.width;
        out.bottom = k.height - c.y - c.height;
    }
    if (k.pivot != undefined) {
        out.pivot_x = k.pivot.x;
        out.pivot_y = k.pivot.y;
    }
    if (s.user_data != undefined && s.user_data.color != undefined) {
        out.color = s.user_data.color;
        out.alpha = s.user_data.alpha;
    }
    return out;
}

/// The names of all slices.
/// @param {Struct} ase
/// @returns {Array<String>}
function aseprite_slice_names(ase) {
    var out = [], i;
    for (i = 0; i < array_length(ase.slices); i++) array_push(out, ase.slices[i].name);
    return out;
}

/// Makes a GameMaker sprite of what is inside a slice in a frame. A 9-slice becomes a GameMaker nine-slice sprite, so
/// draw_sprite_stretched keeps its corners; the pivot becomes the origin. It follows the file with live reload.
/// options: as aseprite_frame_buffer (hide, show, only, palette); the sprite has one frame unless `frames` or `tag` is given.
/// Gives back -1 when the slice isn't in that frame.
/// @param {Struct} ase
/// @param {String} name
/// @param {Real} [frame]
/// @param {Struct} [options]
/// @returns {Asset.GMSprite}
function aseprite_slice_sprite(ase, name, frame = 0, options = {}) {
    var spr = __aseprite_slice_sprite_now(ase, name, frame, options);
    if (spr >= 0) array_push(ase.__made, { sprite: spr, options: options, slice: name, frame: frame });
    return spr;
}

/// @ignore
function __aseprite_slice_sprite_now(ase, name, frame, options) {
    var s = aseprite_slice(ase, name, frame), o, spr, ns;
    if (s == undefined) return -1;
    o = variable_clone(options);
    if (!is_array(o[$ "frames"]) && !is_string(o[$ "tag"])) o.frames = [frame];
    // the part of the slice inside the sprite
    var x0 = max(0, s.x), y0 = max(0, s.y), x1 = min(ase.width, s.x + s.width), y1 = min(ase.height, s.y + s.height);
    if (x1 <= x0 || y1 <= y0) return -1;
    spr = __aseprite_make_sprite(ase, o, [x0, y0, x1 - x0, y1 - y0], s.pivot_x == undefined ? 0 : s.pivot_x - (x0 - s.x), s.pivot_y == undefined ? 0 : s.pivot_y - (y0 - s.y));
    if (spr >= 0 && s.nine_slice) {
        ns = sprite_nineslice_create();
        ns.enabled = true;
        ns.left = s.left;
        ns.top = s.top;
        ns.right = s.right;
        ns.bottom = s.bottom;
        sprite_set_nineslice(spr, ns);
    }
    return spr;
}

/// Draws a 9-slice from the file stretched to w x h at x, y (top left): the corners keep their size, the edges and the centre
/// stretch. A slice without a centre is simply stretched.
/// @param {Struct} ase
/// @param {String} name
/// @param {Real} frame
/// @param {Real} x
/// @param {Real} y
/// @param {Real} w
/// @param {Real} h
/// @param {Constant.Color} [colour]
/// @param {Real} [alpha]
function aseprite_draw_slice(ase, name, frame, x, y, w, h, colour = c_white, alpha = 1) {
    var s = aseprite_slice(ase, name, frame), spr = __aseprite_cache(ase), cols, rows, i, j, sx, sy, sw, sh, dx, dy, dw, dh;
    if (s == undefined || spr < 0) return;
    if (!s.nine_slice) {
        draw_sprite_part_ext(spr, frame, s.x, s.y, s.width, s.height, x, y, w / s.width, h / s.height, colour, alpha);
        return;
    }
    // the corners keep their size; when the space is smaller than the borders, they shrink in proportion
    var l = s.left, r = s.right, t = s.top, b = s.bottom, kx = 1, ky = 1;
    if (l + r > w && l + r > 0) kx = w / (l + r);
    if (t + b > h && t + b > 0) ky = h / (t + b);
    cols = [[s.x, l, x, l * kx], [s.x + l, s.center.width, x + l * kx, max(0, w - (l + r) * kx)], [s.x + l + s.center.width, r, x + w - r * kx, r * kx]];
    rows = [[s.y, t, y, t * ky], [s.y + t, s.center.height, y + t * ky, max(0, h - (t + b) * ky)], [s.y + t + s.center.height, b, y + h - b * ky, b * ky]];
    for (j = 0; j < 3; j++) {
        sy = rows[j][0]; sh = rows[j][1]; dy = rows[j][2]; dh = rows[j][3];
        if (sh <= 0 || dh <= 0) continue;
        for (i = 0; i < 3; i++) {
            sx = cols[i][0]; sw = cols[i][1]; dx = cols[i][2]; dw = cols[i][3];
            if (sw <= 0 || dw <= 0) continue;
            // the cached sprite's origin is the file's origin: parts are taken from its top left corner
            draw_sprite_part_ext(spr, frame, sx, sy, sw, sh, dx, dy, dw / sw, dh / sh, colour, alpha);
        }
    }
}
