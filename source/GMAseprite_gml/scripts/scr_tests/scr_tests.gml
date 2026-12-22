// The self-test of GMAseprite. It runs with GMASEPRITE_AUTOTEST=1, the argument -autotest, ?autotest=1 in a browser, or an
// included file demo_switches.txt with autotest=1. The log (gmaseprite_log.txt) ends with RESULT=PASS or RESULT=FAIL; in a
// browser it is sent to the test server.

function test_web() {
    return os_browser != browser_not_a_browser;
}

function test_log(line) {
    array_push(global.test.lines, line);
    show_debug_message("[gmaseprite] " + line);
    if (test_web()) {
        http_request("/save?name=gmaseprite_log.txt", "POST", ds_map_create(), string_join_ext("\n", global.test.lines) + "\n");
        return;
    }
    var f = file_text_open_append("gmaseprite_log.txt");   // at once: a crash must not take the log with it
    file_text_write_string(f, line);
    file_text_writeln(f);
    file_text_close(f);
}

function test_ok(good, what) {
    if (good) {
        global.test.pass++;
        return true;
    }
    global.test.fail++;
    if (global.test.fail <= 80) test_log("FAIL " + what);
    return false;
}

function test_same(a, b, what) {
    return test_ok(a == b, what + ": " + string(a) + ", expected " + string(b));
}

/// Expected values were written by tools/make_test_files.py with "k" before every key.
function test_e(e, name) {
    return e[$ "k" + name];
}

function test_begin() {
    global.test = { lines: [], pass: 0, fail: 0, jobs: [], done: false, quit_in: 30, expect: undefined, files: {}, timing: [] };
    if (!test_web() && file_exists("gmaseprite_log.txt")) file_delete("gmaseprite_log.txt");
    test_log("GMAseprite " + ASEPRITE_VERSION + ", GameMaker " + GM_runtime_version + (test_web() ? ", browser" : ", os " + string(os_type)) + (code_is_compiled() ? ", compiled" : ""));
    var b = buffer_load("test/expect.json");
    global.test.expect = json_parse(buffer_read(b, buffer_string));
    buffer_delete(b);
    var names = struct_get_names(global.test.expect), i;
    array_sort(names, true);
    for (i = 0; i < array_length(names); i++) {
        var name = string_delete(names[i], 1, 1);
        if (name == "__options") continue;
        test_add("file " + name, test_file, name);
        if (name != "big") test_add("pictures " + name, test_pictures, name);
        test_add("sprites " + name, test_sprites, name);
    }
    // files and pictures that are not ours: the test files of the Rust crate asefile (MIT), with the pictures Aseprite exported
    var lb = buffer_load("test/asefile/list.txt"), rows = string_split(buffer_read(lb, buffer_string), "\n", true);
    buffer_delete(lb);
    for (i = 0; i < array_length(rows); i++) test_add("asefile " + rows[i], test_asefile, rows[i]);
    test_add("layer options", test_options);
    test_add("tag frames", test_sequences);
    test_add("player timing", test_timing);
    test_add("slices", test_slices);
    test_add("9-slice drawing", test_nine);
    test_add("damaged files", test_damaged);
    test_add("live reload", test_live);
    test_add("speed", test_speed);
    test_add("freeing", test_freeing);
}

function test_add(name, f, arg = undefined) {
    array_push(global.test.jobs, { title: name, f: f, arg: arg });
}

/// One job in each Draw event.
function test_draw() {
    var t = global.test;
    if (t.done) {
        t.quit_in--;
        if (t.quit_in == 0 && !test_web()) game_end();
        return;
    }
    if (array_length(t.jobs) > 0) {
        var j = array_shift(t.jobs), fails = t.fail, t0 = get_timer(), f = j.f;
        try {
            f(j.arg);
        }
        catch (e) {
            test_ok(false, j.title + " stopped: " + e.longMessage);
        }
        test_log((t.fail == fails ? "ok   " : "BAD  ") + j.title + " (" + string(round((get_timer() - t0) / 1000)) + " ms)");
        return;
    }
    test_log("checks: " + string(t.pass) + " passed, " + string(t.fail) + " failed");
    test_log("RESULT=" + (t.fail == 0 ? "PASS" : "FAIL"));
    t.done = true;
}

/// A loaded test file (loaded once).
function test_get(name) {
    var a = global.test.files[$ name];
    if (a == undefined) {
        a = aseprite_load("test/" + name + ".aseprite");
        if (!test_ok(a != undefined, name + " loads: " + aseprite_error())) return undefined;
        global.test.files[$ name] = a;
    }
    return a;
}

// ---- comparing values ----------------------------------------------------------------------------------

/// Compares a value read by GMAseprite with what Python read from the same file.
function test_value(a, e, what) {
    var i, names, k;
    if (is_string(e)) return test_ok(is_string(a) ? a == e : string(a) == e, what + ": " + string(a) + ", expected " + e);
    if (is_bool(e)) return test_ok(!is_undefined(a) && (a ? true : false) == e, what + ": " + string(a) + ", expected " + string(e));
    if (is_numeric(e)) return test_ok(is_numeric(a) && abs(a - e) <= 0.000001 * max(1, abs(e)), what + ": " + string(a) + ", expected " + string(e));
    if (is_array(e)) {
        if (is_struct(a)) {
            // points, sizes and rectangles
            if (array_length(e) == 4) return test_value([a.x, a.y, a.width, a.height], e, what);
            if (variable_struct_exists(a, "width")) return test_value([a.width, a.height], e, what);
            return test_value([a.x, a.y], e, what);
        }
        if (!test_ok(is_array(a) && array_length(a) == array_length(e), what + ": length " + (is_array(a) ? string(array_length(a)) : string(a)) + ", expected " + string(array_length(e)))) return false;
        for (i = 0; i < array_length(e); i++) test_value(a[i], e[i], what + "[" + string(i) + "]");
        return true;
    }
    if (is_struct(e)) {
        if (!test_ok(is_struct(a), what + " is a map")) return false;
        names = struct_get_names(e);
        for (i = 0; i < array_length(names); i++) {
            k = string_delete(names[i], 1, 1);
            test_value(aseprite_property(a, k), e[$ names[i]], what + "." + k);
        }
        return true;
    }
    return test_ok(is_undefined(a), what + ": " + string(a) + ", expected nothing");
}

/// User data read by GMAseprite against Python's { text, color [r, g, b, a], properties { 0: {...}, 1: {...} } }.
function test_user_data(a, e, what) {
    if (is_undefined(e)) return test_ok(is_undefined(a), what + ": unexpected user data");
    if (!test_ok(is_struct(a), what + ": no user data")) return false;
    test_value(a.text, test_e(e, "text"), what + " text");
    var c = test_e(e, "color");
    if (is_array(c)) {
        test_same(a.color, make_colour_rgb(c[0], c[1], c[2]), what + " colour");
        test_ok(abs(a.alpha - c[3] / 255) < 0.0001, what + " alpha");
    }
    else test_ok(is_undefined(a.color), what + ": unexpected colour");
    var p = test_e(e, "properties");
    if (is_struct(p)) {
        if (!is_undefined(p[$ "k0"])) test_value(a.properties, p[$ "k0"], what + " properties");
        if (!is_undefined(p[$ "k1"])) test_value(is_struct(a.extensions) ? a.extensions[$ "kaguva/test"] : undefined, p[$ "k1"], what + " extension properties");
    }
    return true;
}

// ---- files -----------------------------------------------------------------------------------------------

function test_file(name) {
    var a = test_get(name), e = test_e(global.test.expect, name), i, list, el, ly, t, c, names, k, parts;
    static kinds = ["image", "group", "tilemap"];
    static dirs = ["forward", "reverse", "pingpong", "pingpong_reverse"];
    if (a == undefined) return;
    test_same(a.width, test_e(e, "w"), name + " width");
    test_same(a.height, test_e(e, "h"), name + " height");
    test_same(a.depth, test_e(e, "depth"), name + " depth");
    list = test_e(e, "durations");
    test_same(a.frame_count, array_length(list), name + " frames");
    for (i = 0; i < min(a.frame_count, array_length(list)); i++) test_same(aseprite_frame_duration(a, i), list[i], name + " frame " + string(i) + " duration");
    list = test_e(e, "layers");
    test_same(array_length(a.layers), array_length(list), name + " layers");
    for (i = 0; i < min(array_length(a.layers), array_length(list)); i++) {
        el = list[i];
        ly = a.layers[i];
        test_same(ly.name, test_e(el, "name"), name + " layer " + string(i) + " name");
        test_same(ly.kind, kinds[test_e(el, "kind")], name + " layer " + ly.name + " kind");
        test_same(ly.level, test_e(el, "level"), name + " layer " + ly.name + " level");
        test_same(ly.blend, test_e(el, "blend"), name + " layer " + ly.name + " blend");
        test_same(ly.opacity, test_e(el, "opacity"), name + " layer " + ly.name + " opacity");
        test_same(ly.visible, test_e(el, "visible"), name + " layer " + ly.name + " visible");
        test_user_data(ly.user_data, test_e(el, "user_data"), name + " layer " + ly.name);
        test_ok(aseprite_layer(a, ly.name) != undefined, name + " layer by name " + ly.name);
    }
    list = test_e(e, "tags");
    test_same(array_length(a.tags), array_length(list), name + " tags");
    for (i = 0; i < min(array_length(a.tags), array_length(list)); i++) {
        el = list[i];
        t = a.tags[i];
        test_same(t.name, test_e(el, "name"), name + " tag name");
        test_same(t.from, test_e(el, "from"), name + " tag " + t.name + " from");
        test_same(t.to, test_e(el, "to"), name + " tag " + t.name + " to");
        test_same(t.direction, dirs[test_e(el, "direction")], name + " tag " + t.name + " direction");
        test_same(t.repeats, test_e(el, "repeat"), name + " tag " + t.name + " repeats");
        c = test_e(el, "color");
        test_same(t.color, make_colour_rgb(c[0], c[1], c[2]), name + " tag " + t.name + " colour");
        test_user_data(t.user_data, test_e(el, "user_data"), name + " tag " + t.name);
        test_ok(aseprite_tag(a, t.name) != undefined, name + " tag by name");
    }
    test_user_data(a.user_data, test_e(e, "user_data"), name + " sprite");
    if (a.color_mode == "indexed") {
        test_same(a.transparent_index, test_e(e, "transparent"), name + " transparent index");
        list = test_e(e, "palette");
        test_same(array_length(a.palette), array_length(list), name + " palette size");
        for (i = 0; i < min(array_length(a.palette), array_length(list)); i++) {
            el = list[i];
            test_ok(a.palette[i].red == el[0] && a.palette[i].green == el[1] && a.palette[i].blue == el[2] && a.palette[i].alpha_byte == el[3],
                    name + " palette " + string(i) + ": " + string([a.palette[i].red, a.palette[i].green, a.palette[i].blue, a.palette[i].alpha_byte]) + ", expected " + string(el));
        }
    }
    // cels, as written (links not followed)
    var cels = test_e(e, "cels");
    names = struct_get_names(cels);
    for (i = 0; i < array_length(names); i++) {
        parts = string_split(string_delete(names[i], 1, 1), "_");
        var li = real(parts[0]), f = real(parts[1]), own = a.__cels[li][f];
        el = cels[$ names[i]];
        if (!test_ok(own != undefined, name + " cel " + names[i])) continue;
        test_same(own.x, test_e(el, "x"), name + " cel " + names[i] + " x");
        test_same(own.y, test_e(el, "y"), name + " cel " + names[i] + " y");
        test_same(own.opacity, test_e(el, "opacity"), name + " cel " + names[i] + " opacity");
        test_same(own.z_index, test_e(el, "z"), name + " cel " + names[i] + " z-index");
        test_user_data(own.user_data, test_e(el, "user_data"), name + " cel " + names[i]);
        test_ok(aseprite_cel(a, li, f) != undefined || own.kind == 1, name + " aseprite_cel " + names[i]);
    }
}

/// Every pixel the same as the reference, or both fully see-through. Gives back [pixels that differ, largest difference].
function test_diff(b1, b2, n) {
    var i, v, w, bad = 0, worst = 0, k;
    for (i = 0; i < n; i++) {
        v = buffer_peek(b1, i * 4, buffer_u32);
        w = buffer_peek(b2, i * 4, buffer_u32);
        if (v == w) continue;
        if (floor(v / 16777216) == 0 && floor(w / 16777216) == 0) continue;
        bad++;
        for (k = 0; k < 4; k++) worst = max(worst, abs(buffer_peek(b1, i * 4 + k, buffer_u8) - buffer_peek(b2, i * 4 + k, buffer_u8)));
    }
    return [bad, worst];
}

/// Logs the first pixels that differ, as "x,y: got r g b a, expected r g b a".
function test_first_diff(b1, b2, n, w) {
    var i, k, shown = 0, t1, t2;
    for (i = 0; i < n && shown < 3; i++) {
        if (buffer_peek(b1, i * 4, buffer_u32) == buffer_peek(b2, i * 4, buffer_u32)) continue;
        t1 = ""; t2 = "";
        for (k = 0; k < 4; k++) {
            t1 += " " + string(buffer_peek(b1, i * 4 + k, buffer_u8));
            t2 += " " + string(buffer_peek(b2, i * 4 + k, buffer_u8));
        }
        test_log("  " + string(i mod w) + "," + string(floor(i / w)) + ":" + t1 + ", expected" + t2);
        shown++;
    }
}

function test_ref(file, n) {
    var r = buffer_load("test/ref/" + file + ".rgba");
    if (r < 0 || !buffer_exists(r)) return undefined;
    if (buffer_get_size(r) != n * 4) { buffer_delete(r); return undefined; }
    return r;
}

function test_pictures(name) {
    var a = test_get(name), f, b, r, d, n;
    if (a == undefined) return;
    n = a.width * a.height;
    for (f = 0; f < a.frame_count; f++) {
        r = test_ref(name + "_" + string(f), n);
        if (!test_ok(r != undefined, name + " reference " + string(f))) continue;
        b = aseprite_frame_buffer(a, f);
        d = test_diff(b, r, n);
        if (d[0] > 0) test_first_diff(b, r, n, a.width);
        test_ok(d[0] == 0, name + " frame " + string(f) + ": " + string(d[0]) + " pixels differ, by up to " + string(d[1]));
        buffer_delete(b);
        buffer_delete(r);
    }
}

/// One picture that Aseprite exported, against ours. row: "name frame width height".
function test_asefile(row) {
    var p = string_split(row, " "), name = p[0], f = real(p[1]), n = real(p[2]) * real(p[3]);
    var a = aseprite_load("test/asefile/" + name + ".aseprite");
    if (!test_ok(a != undefined, "asefile " + name + " loads " + aseprite_error())) return;
    var z = buffer_load("test/asefile/" + name + "_" + string(f) + ".rgba.z");
    var r = __aseprite_unzip(z, 0, buffer_get_size(z), n * 4);
    buffer_delete(z);
    if (test_ok(!is_string(r), "asefile " + name + " reference unpacks")) {
        var b = aseprite_frame_buffer(a, f), d = test_diff(b, r, n);
        if (d[0] > 0) test_first_diff(b, r, n, real(p[2]));
        test_ok(d[0] == 0, "asefile " + name + " frame " + string(f) + ": " + string(d[0]) + " pixels differ, by up to " + string(d[1]));
        buffer_delete(b);
        buffer_delete(r);
    }
    aseprite_free(a);
}

/// The sprite made from a file, drawn without blending, gives back the same pixels as the frame buffers.
function test_sprites(name) {
    var a = test_get(name), spr, f, s, b, g, d, n, worst = 0, bad = 0;
    if (a == undefined) return;
    spr = aseprite_sprite(a);
    if (!test_ok(sprite_exists(spr), name + " sprite")) return;
    test_same(sprite_get_number(spr), a.frame_count, name + " sprite frames");
    test_same(sprite_get_width(spr), a.width, name + " sprite width");
    n = a.width * a.height;
    s = surface_create(a.width, a.height);
    g = buffer_create(n * 4, buffer_fixed, 1);
    for (f = 0; f < a.frame_count; f++) {
        surface_set_target(s);
        draw_clear_alpha(c_black, 0);
        gpu_set_blendenable(false);
        draw_sprite(spr, f, sprite_get_xoffset(spr), sprite_get_yoffset(spr));
        gpu_set_blendenable(true);
        surface_reset_target();
        buffer_get_surface(g, s, 0);
        b = aseprite_frame_buffer(a, f);
        d = test_diff(g, b, n);
        bad += d[0];
        worst = max(worst, d[1]);
        buffer_delete(b);
    }
    test_ok(bad == 0, name + " sprite pixels: " + string(bad) + " differ, by up to " + string(worst));
    buffer_delete(g);
    surface_free(s);
    sprite_delete(spr);
    array_pop(a.__made);
}

function test_options() {
    var cases = test_e(global.test.expect, "__options"), i, c, a, o, src, names, k, b, r, d, n, p;
    for (i = 0; i < array_length(cases); i++) {
        c = cases[i];
        a = test_get(test_e(c, "file"));
        if (a == undefined) continue;
        src = test_e(c, "options");
        o = {};
        names = struct_get_names(src);
        for (k = 0; k < array_length(names); k++) o[$ string_delete(names[k], 1, 1)] = src[$ names[k]];
        if (o[$ "palette"] == "reversed") {
            p = [];
            for (k = array_length(a.palette) - 1; k >= 0; k--) array_push(p, [a.palette[k].red, a.palette[k].green, a.palette[k].blue, a.palette[k].alpha_byte]);
            o.palette = p;
        }
        n = a.width * a.height;
        r = test_ref(test_e(c, "ref"), n);
        if (!test_ok(r != undefined, "option reference " + string(i))) continue;
        b = aseprite_frame_buffer(a, test_e(c, "frame"), o);
        d = test_diff(b, r, n);
        test_ok(d[0] == 0, "options " + string(i) + " (" + test_e(c, "file") + " " + json_stringify(src) + "): " + string(d[0]) + " pixels differ, by up to " + string(d[1]));
        buffer_delete(b);
        buffer_delete(r);
    }
}

// ---- animation -------------------------------------------------------------------------------------------

function test_sequences() {
    var a = test_get("tags"), seq = test_e(test_e(global.test.expect, "tags"), "sequences"), names = struct_get_names(seq), i, s, tag, t;
    for (i = 0; i < array_length(names); i++) {
        tag = string_delete(names[i], 1, 1);
        s = seq[$ names[i]];
        test_value(aseprite_tag_frames(a, tag, 30, { loop: true }), test_e(s, "loop"), "tag " + tag + " played for ever");
        test_value(aseprite_tag_frames(a, tag, 60, { loop: false }), test_e(s, "once"), "tag " + tag + " played as the file says");
        // the default: as the file says, and for ever when it says 0
        t = aseprite_tag(a, tag);
        test_value(aseprite_tag_frames(a, tag, t.repeats == 0 ? 30 : 60), test_e(s, t.repeats == 0 ? "loop" : "once"), "tag " + tag + " by default");
    }
    test_value(aseprite_tag_frames(a, undefined, 14), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 0, 1], "all frames");
}

function test_timing() {
    var a = test_get("tags"), p, frames = [], ends = 0, changes = 0, i;
    // walk: 0-3 with 100, 100, 120, 80 ms
    p = aseprite_player(a, "walk", { on_frame: function(pl, f) { global.test.changes++; } });
    global.test.changes = 0;
    repeat (16) {
        aseprite_player_step(p, 25);
        array_push(frames, aseprite_player_frame(p));
    }
    test_value(frames, [0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 0], "walk every 25 ms");
    test_same(global.test.changes, 4, "on_frame calls");
    // a big step crosses several frames
    aseprite_player_play(p, "walk");
    aseprite_player_step(p, 401);
    test_same(aseprite_player_frame(p), 0, "after 401 ms");
    aseprite_player_step(p, 100);
    test_same(aseprite_player_frame(p), 1, "after 501 ms");
    // speed
    aseprite_player_play(p, "walk");
    aseprite_player_set_speed(p, 2);
    aseprite_player_step(p);   // delta_time based: just runs
    aseprite_player_set_speed(p, 1);
    // once: stops on its last frame and says so
    global.test.ends = 0;
    p = aseprite_player(a, "back", { on_finish: function(pl) { global.test.ends++; } });
    aseprite_player_step(p, 10000);
    test_ok(aseprite_player_finished(p), "back finishes");
    test_same(aseprite_player_frame(p), 4, "back ends on its first frame");
    test_same(global.test.ends, 1, "on_finish once");
    aseprite_player_step(p, 1000);
    test_same(global.test.ends, 1, "on_finish not again");
    // pause
    p = aseprite_player(a, "walk");
    aseprite_player_pause(p, true);
    aseprite_player_step(p, 1000);
    test_same(aseprite_player_frame(p), 0, "paused");
    aseprite_player_pause(p, false);
    aseprite_player_step(p, 100);
    test_same(aseprite_player_frame(p), 1, "going on");
    // restart = false keeps going
    aseprite_player_play(p, "walk", false);
    test_same(aseprite_player_frame(p), 1, "play the same tag again without restart");
    aseprite_player_play(p, "pong");
    test_same(aseprite_player_frame(p), 7, "pong starts at 7");
    aseprite_player_play(p, "gnop");
    test_same(aseprite_player_frame(p), 10, "gnop starts at 10");
    aseprite_player_play(p, "no such tag");
    test_same(aseprite_player_frame(p), 0, "an unknown tag plays every frame");
}

// ---- slices -----------------------------------------------------------------------------------------------

function test_slices() {
    var a = test_get("slices"), list = test_e(test_e(global.test.expect, "slices"), "slices"), i, j, f, s, e, keys, k, best, c, p, spr, ns;
    test_value(aseprite_slice_names(a), ["panel", "hit", "feet"], "slice names");
    for (i = 0; i < array_length(list); i++) {
        e = list[i];
        keys = test_e(e, "keys");
        for (f = 0; f < a.frame_count + 1; f++) {
            best = undefined;
            for (j = 0; j < array_length(keys); j++) if (test_e(keys[j], "frame") <= f) best = keys[j];
            s = aseprite_slice(a, test_e(e, "name"), f);
            var what = "slice " + test_e(e, "name") + " frame " + string(f);
            if (best == undefined || test_e(best, "w") == 0) {
                test_ok(s == undefined, what + " hidden");
                continue;
            }
            if (!test_ok(s != undefined, what + " found")) continue;
            test_value([s.x, s.y, s.width, s.height], [test_e(best, "x"), test_e(best, "y"), test_e(best, "w"), test_e(best, "h")], what);
            c = test_e(best, "center");
            if (is_array(c)) {
                test_ok(s.nine_slice, what + " is a 9-slice");
                test_value([s.left, s.top, s.right, s.bottom], [c[0], c[1], test_e(best, "w") - c[0] - c[2], test_e(best, "h") - c[1] - c[3]], what + " borders");
            }
            else test_ok(!s.nine_slice, what + " is not a 9-slice");
            p = test_e(best, "pivot");
            if (is_array(p)) test_value([s.pivot_x, s.pivot_y], p, what + " pivot");
            else test_ok(s.pivot_x == undefined, what + " has no pivot");
        }
        test_user_data(a.slices[i].user_data, test_e(e, "user_data"), "slice " + test_e(e, "name"));
    }
    test_ok(aseprite_slice(a, "no such slice") == undefined, "unknown slice");
    // a slice sprite: GameMaker's nine-slice and the pivot as origin
    spr = aseprite_slice_sprite(a, "panel", 2);
    if (test_ok(sprite_exists(spr), "slice sprite")) {
        test_same(sprite_get_width(spr), 44, "slice sprite width");
        test_same(sprite_get_height(spr), 30, "slice sprite height");
        test_same(sprite_get_xoffset(spr), 22, "slice sprite origin x (pivot)");
        test_same(sprite_get_yoffset(spr), 29, "slice sprite origin y (pivot)");
        ns = sprite_get_nineslice(spr);
        test_ok(ns.enabled && ns.left == 5 && ns.top == 5 && ns.right == 5 && ns.bottom == 5, "slice sprite nine-slice " + string(ns.left) + " " + string(ns.top) + " " + string(ns.right) + " " + string(ns.bottom));
        sprite_delete(spr);
        array_pop(a.__made);
    }
    test_same(aseprite_slice_sprite(a, "hit", 1), -1, "a hidden slice makes no sprite");
    // the origin from a pivot at load time
    var b = aseprite_load("test/slices.aseprite", { pivot: "feet" });
    test_same(b.origin_x, 20, "origin from pivot x");
    test_same(b.origin_y, 28, "origin from pivot y");
    aseprite_free(b);
    b = aseprite_load("test/slices.aseprite", { origin: "center" });
    test_same(b.origin_x, 24, "centre origin");
    aseprite_free(b);
}

/// The panel drawn twice as large in its middle: corners as they are, edges and centre doubled.
function test_nine() {
    var a = test_get("slices"), W = 84, H = 52, s = surface_create(W, H), g = buffer_create(W * H * 4, buffer_fixed, 1), fb = aseprite_frame_buffer(a, 0);
    var px, py, sx, sy, bad = 0, v, w;
    surface_set_target(s);
    draw_clear_alpha(c_black, 0);
    gpu_set_blendenable(false);
    var filter = gpu_get_tex_filter();
    gpu_set_tex_filter(false);
    aseprite_draw_slice(a, "panel", 0, 0, 0, W, H);
    gpu_set_tex_filter(filter);
    gpu_set_blendenable(true);
    surface_reset_target();
    buffer_get_surface(g, s, 0);
    for (py = 0; py < H; py++) {
        sy = py < 6 ? py : (py < 46 ? 6 + (py - 6) div 2 : 26 + (py - 46));
        for (px = 0; px < W; px++) {
            sx = px < 6 ? px : (px < 78 ? 6 + (px - 6) div 2 : 42 + (px - 78));
            v = buffer_peek(g, (py * W + px) * 4, buffer_u32);
            w = buffer_peek(fb, (sy * a.width + sx) * 4, buffer_u32);
            if (v != w && !(floor(v / 16777216) == 0 && floor(w / 16777216) == 0)) {
                if (bad < 6) test_log("  9-slice " + string(px) + "," + string(py) + ": " + string(v) + " expected " + string(w) + " (" + string(sx) + "," + string(sy) + ")");
                bad++;
            }
        }
    }
    test_ok(bad == 0, "9-slice drawn: " + string(bad) + " pixels differ");
    buffer_delete(g);
    buffer_delete(fb);
    surface_free(s);
}

// ---- damaged files, live reload, speed ----------------------------------------------------------------------

function test_damaged() {
    var list = ["bad_short", "bad_cut", "bad_magic", "bad_zlib", "bad_empty"], i, a;
    for (i = 0; i < array_length(list); i++) {
        a = aseprite_load("test/" + list[i] + ".aseprite");
        if (a == undefined) test_ok(aseprite_error() != "", list[i] + " says why");
        else {
            // damaged pixels may still read: it must draw without stopping
            var b = aseprite_frame_buffer(a, 0);
            buffer_delete(b);
            aseprite_free(a);
            test_ok(list[i] == "bad_zlib", list[i] + " should not load");
        }
    }
    test_ok(aseprite_load("test/no_such_file.aseprite") == undefined && aseprite_error() != "", "a missing file");
    a = aseprite_load("test/basic.aseprite");
    test_ok(a != undefined && aseprite_error() == "", "a good file after bad ones");
    aseprite_free(a);
}

function test_save_copy(from, to) {
    var b = buffer_load(from);
    buffer_save(b, to);
    buffer_delete(b);
}

function test_live() {
    if (test_web() || !(os_type == os_windows || os_type == os_macosx || os_type == os_linux)) {
        test_same(aseprite_live(true), "", "live reload says it can't work here");
        aseprite_live(false);
        test_log("     live reload is for desktop only");
        return;
    }
    var file = "gmaseprite_live.aseprite", a, spr, slice_spr, p;
    test_save_copy("test/slices.aseprite", file);
    aseprite_live(true, "");
    a = aseprite_load(file);
    if (!test_ok(a != undefined, "live file loads: " + aseprite_error())) return;
    spr = aseprite_sprite(a);
    slice_spr = aseprite_slice_sprite(a, "panel", 0);
    p = aseprite_player(a);
    global.test.reloads = 0;
    aseprite_on_reload(a, function(ase) { global.test.reloads++; });
    test_same(aseprite_live_check(), 0, "nothing changed yet");
    test_save_copy("test/tags.aseprite", file);
    test_same(aseprite_live_check(), 1, "a change is seen");
    test_same(global.test.reloads, 1, "on_reload called");
    test_same(a.frame_count, 12, "the struct has the new file");
    test_ok(sprite_exists(spr) && sprite_get_number(spr) == 12, "the same sprite has the new frames");
    test_same(sprite_get_width(spr), 16, "the same sprite has the new size");
    test_ok(sprite_exists(slice_spr), "a slice sprite whose slice went away stays");
    aseprite_player_step(p, 5000);
    test_ok(aseprite_player_frame(p) < 12, "the player goes on in the new file");
    // a damaged save (half written): the old contents stay until it is whole again
    var b = buffer_load("test/basic.aseprite"), c = buffer_create(100, buffer_fixed, 1);
    buffer_copy(b, 0, 100, c, 0);
    buffer_save(c, file);
    buffer_delete(c);
    test_same(aseprite_live_check(), 0, "a half written file is not taken");
    test_same(a.frame_count, 12, "the old contents stay");
    test_same(aseprite_live_check(), 0, "and it is not tried again while it doesn't change");
    buffer_save(b, file);
    buffer_delete(b);
    test_same(aseprite_live_check(), 1, "the whole file is taken");
    test_same(sprite_get_number(spr), 4, "sprite follows again");
    test_same(global.test.reloads, 2, "on_reload called again");
    aseprite_free(a);
    test_save_copy("test/tags.aseprite", file);
    test_same(aseprite_live_check(), 0, "a freed file is not watched");
    sprite_delete(spr);
    sprite_delete(slice_spr);
    aseprite_live(false);
    file_delete(file);
    // the IDE's datafiles folder when run from the IDE, else "" (this test is a built game)
    test_log("     live folder when run from the IDE: datafiles of " + GM_project_filename);
}

function test_speed() {
    var t0 = get_timer(), a = aseprite_load("test/big.aseprite"), t1 = get_timer(), f, b, spr;
    if (!test_ok(a != undefined, "big loads")) return;
    for (f = 0; f < a.frame_count; f++) {
        b = aseprite_frame_buffer(a, f);
        buffer_delete(b);
    }
    var t2 = get_timer();
    spr = aseprite_sprite(a);
    var t3 = get_timer();
    test_log("     128x128, 6 layers, 8 frames: load " + string(round((t1 - t0) / 1000)) + " ms, draw all frames " + string(round((t2 - t1) / 1000)) + " ms, sprite " + string(round((t3 - t2) / 1000)) + " ms");
    // the blend modes file: 19 frames, every pixel through a blend mode
    t0 = get_timer();
    var m = aseprite_load("test/blend_noise.aseprite");
    for (f = 0; f < m.frame_count; f++) { b = aseprite_frame_buffer(m, f); buffer_delete(b); }
    test_log("     24x24, 19 frames of blend modes: " + string(round((get_timer() - t0) / 1000)) + " ms");
    aseprite_free(m);
    // the biggest test file (525 KB, uncompressed cels): load, then compose its first frame
    t0 = get_timer();
    m = aseprite_load("test/asefile/blend_addition.aseprite");
    t1 = get_timer();
    if (test_ok(m != undefined, "biggest file loads")) {
        b = aseprite_frame_buffer(m, 0); buffer_delete(b);
        test_log("     biggest test file (525 KB, " + string(m.width) + "x" + string(m.height) + ", " + string(array_length(m.layers)) + " layers): load "
            + string(round((t1 - t0) / 1000)) + " ms, first frame " + string(round((get_timer() - t1) / 1000)) + " ms");
        aseprite_free(m);
    }
    sprite_delete(spr);
    aseprite_free(a);
}

function test_freeing() {
    var names = struct_get_names(global.test.files), i, a;
    for (i = 0; i < array_length(names); i++) {
        a = global.test.files[$ names[i]];
        aseprite_free(a);
        test_ok(a.__freed, names[i] + " freed");
        aseprite_free(a);   // twice does nothing
    }
}
