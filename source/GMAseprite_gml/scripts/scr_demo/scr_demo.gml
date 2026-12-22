// The demo: a knight from an Aseprite file with its tags, palettes and a hidden hat layer, a 9-slice window, and live reload.

/// True when the game was started with a switch: GMASEPRITE_<NAME> in the environment, -name or name=... as an argument
/// (?name=1 in a browser), or the name in an included file demo_switches.txt.
function demo_switch(name) {
    var i, t, f;
    if (os_browser == browser_not_a_browser) if (environment_get_variable("GMASEPRITE_" + string_upper(name)) != "") return true;
    for (i = 0; i <= parameter_count(); i++) {
        t = parameter_string(i);
        if (t == "-" + name || string_pos(name + "=", t) > 0) return true;
    }
    if (os_browser == browser_not_a_browser && file_exists("demo_switches.txt")) {
        f = file_text_open_read("demo_switches.txt");
        t = file_text_read_string(f);
        file_text_close(f);
        return string_pos(name, t) > 0;
    }
    return false;
}

function demo_begin(shots) {
    var folder = aseprite_live(true);   // the project's datafiles when run from the IDE
    global.demo = {
        hero: aseprite_load("demo/hero.aseprite", { pivot: "feet" }),
        panel: aseprite_load("demo/panel.aseprite"),
        folder: folder, palette: 0, hat: false, hitbox: false, x: 640, face: 1, attack: false, sprites: {}, reloads: 0,
        shots: shots, time: 0, buttons: [], said: ""
    };
    var d = global.demo;
    if (d.hero == undefined || d.panel == undefined) {
        d.said = "Could not load the demo files: " + aseprite_error();
        return;
    }
    d.player = aseprite_player(d.hero, "idle");
    // a small player for each tag along the bottom
    d.minis = [];
    for (var i = 0; i < array_length(d.hero.tags); i++) array_push(d.minis, aseprite_player(d.hero, d.hero.tags[i].name, { loop: true }));
    aseprite_on_reload(d.hero, function(ase) { global.demo.reloads++; global.demo.said = "Reloaded hero.aseprite"; });
    aseprite_on_reload(d.panel, function(ase) { global.demo.reloads++; global.demo.said = "Reloaded panel.aseprite"; });
    d.panel_sprite = aseprite_slice_sprite(d.panel, "window");   // a GameMaker nine-slice sprite
}

/// The palettes the knight can wear: the file's own, and two made by changing a few entries.
function demo_palette(n) {
    var h = global.demo.hero, p = [], i, e;
    for (i = 0; i < array_length(h.palette); i++) {
        e = h.palette[i];
        array_push(p, [e.red, e.green, e.blue, e.alpha_byte]);
    }
    if (n == 1) {   // gold armour, blue cape
        p[4] = [255, 236, 150, 255]; p[5] = [222, 178, 70, 255]; p[6] = [150, 104, 40, 255]; p[7] = [70, 110, 230, 255]; p[8] = [40, 60, 160, 255];
    }
    else if (n == 2) {   // dark armour, green cape
        p[4] = [110, 110, 130, 255]; p[5] = [70, 70, 90, 255]; p[6] = [40, 40, 56, 255]; p[7] = [70, 170, 90, 255]; p[8] = [36, 110, 60, 255];
    }
    return p;
}

/// The sprite of the knight for a palette and hat; made once, then live reload keeps it up to date.
function demo_sprite() {
    var d = global.demo, key = string(d.palette) + (d.hat ? "h" : ""), s = d.sprites[$ key];
    if (s == undefined) {
        s = aseprite_sprite(d.hero, { palette: demo_palette(d.palette), show: d.hat ? ["Hat"] : [] });
        d.sprites[$ key] = s;
    }
    return s;
}

function demo_step() {
    var d = global.demo, k, b, i, mx = device_mouse_x(0), my = device_mouse_y(0);
    if (d.hero == undefined) return;
    d.time += delta_time / 1000000;
    var left = keyboard_check(vk_left) || keyboard_check(ord("A")), right = keyboard_check(vk_right) || keyboard_check(ord("D"));
    var press = function(key, label) {
        if (keyboard_check_pressed(key)) return true;
        var bb = global.demo.buttons, j;
        if (!device_mouse_check_button_pressed(0, mb_left)) return false;
        for (j = 0; j < array_length(bb); j++) {
            if (bb[j].label == label && point_in_rectangle(device_mouse_x(0), device_mouse_y(0), bb[j].x, bb[j].y, bb[j].x + bb[j].w, bb[j].y + bb[j].h)) return true;
        }
        return false;
    };
    // pointer: hold on the left or right half of the play area to walk
    if (device_mouse_check_button(0, mb_left) && my > 120 && my < 560) {
        if (mx < 480) left = true; else if (mx > 800) right = true;
    }
    if (press(vk_space, "attack")) {
        d.attack = true;
        aseprite_player_play(d.player, "attack");
    }
    if (press(ord("J"), "hurt")) {
        d.attack = true;
        aseprite_player_play(d.player, "hurt");
    }
    if (press(ord("P"), "palette")) d.palette = (d.palette + 1) mod 3;
    if (press(ord("H"), "hat")) d.hat = !d.hat;
    if (press(ord("B"), "hit box")) d.hitbox = !d.hitbox;
    if (d.attack) {
        if (aseprite_player_finished(d.player)) d.attack = false;
    }
    else if (left || right) {
        d.face = left ? -1 : 1;
        d.x = clamp(d.x + d.face * 120 * delta_time / 1000000, 200, 1080);
        aseprite_player_play(d.player, "walk", false);
    }
    else aseprite_player_play(d.player, "idle", false);
    aseprite_player_step(d.player);
    for (i = 0; i < array_length(d.minis); i++) aseprite_player_step(d.minis[i]);
    // -shots: a picture of the demo for the README, after a moment of play
    if (d.shots) {
        d.shot_steps = (d[$ "shot_steps"] ?? 0) + 1;
        if (d.shot_steps == 40) { d.palette = 1; d.hat = true; d.hitbox = true; }
        if (d.shot_steps == 100) {
            d.attack = true;
            aseprite_player_play(d.player, "attack");
        }
        if (d.shot_steps == 112) {
            surface_save(application_surface, "gmaseprite_demo.png");
            game_end();
        }
    }
}

function demo_button(x, y, w, h, label, key) {
    var d = global.demo;
    array_push(d.buttons, { x: x, y: y, w: w, h: h, label: label });
    draw_sprite_stretched(d.panel_sprite, 0, x, y, w, h);
    draw_set_halign(fa_center);
    draw_set_valign(fa_middle);
    draw_text_transformed(x + w / 2, y + h / 2 - 8, label, 1.6, 1.6, 0);
    draw_set_colour(make_colour_rgb(236, 196, 92));
    draw_text(x + w / 2, y + h / 2 + 14, key);
    draw_set_colour(c_white);
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
}

function demo_draw() {
    var d = global.demo, i, s, spr, f, t;
    draw_clear(make_colour_rgb(28, 30, 44));
    if (d.hero == undefined) {
        draw_text(20, 20, d.said);
        return;
    }
    d.buttons = [];
    // ground
    draw_set_colour(make_colour_rgb(44, 48, 70));
    draw_rectangle(0, 470, 1280, 720, false);
    draw_set_colour(c_white);
    // the knight, six times larger, around the pivot of the slice "feet"
    spr = demo_sprite();
    f = aseprite_player_frame(d.player);
    draw_sprite_ext(spr, f, d.x, 470, 6 * d.face, 6, 0, c_white, 1);
    if (d.hitbox) {
        s = aseprite_slice(d.hero, "hitbox", f);
        if (s != undefined) {
            var x0 = d.face > 0 ? d.x + (s.x - d.hero.origin_x) * 6 : d.x - (s.x + s.width - d.hero.origin_x) * 6;
            draw_set_colour(s.color);
            draw_set_alpha(0.8);
            for (var t = 0; t < 3; t++) draw_rectangle(x0 + t, 470 + (s.y - d.hero.origin_y) * 6 + t, x0 + s.width * 6 - t, 470 + (s.y + s.height - d.hero.origin_y) * 6 - t, true);
            draw_set_alpha(1);
            draw_set_colour(c_white);
        }
    }
    // the window: a 9-slice that changes size, drawn by GameMaker's own nine-slice sprite
    var pw = 440 + sin(d.time * 1.3) * 40, ph = 236 + sin(d.time * 0.9) * 20;
    draw_sprite_stretched(d.panel_sprite, 0, 20, 20, pw, ph);
    t = aseprite_tag(d.hero, d.player.tag);
    var lines = [
        "GMAseprite " + ASEPRITE_VERSION,
        "tag: " + string(d.player.tag) + (t != undefined ? " (" + t.direction + ")" : ""),
        "frame " + string(f) + ", " + string(aseprite_frame_duration(d.hero, f)) + " ms",
        "layers: " + string(array_length(d.hero.layers)) + ", palette: " + string(d.palette),
    ];
    array_push(lines, "this window: a 9-slice");
    if (d.player.tag == "attack") array_push(lines, "damage " + string(aseprite_property(t.user_data, "damage", 0)) + ", sound \"" + aseprite_property(t.user_data, "sound", "") + "\"");
    for (i = 0; i < array_length(lines); i++) draw_text_transformed(44, 40 + i * 28, lines[i], 1.4, 1.4, 0);
    // live reload
    var live = d.folder == "" ? "Live reload: run from the IDE (Windows, Mac, Linux)" : "Live reload: save hero.aseprite in Aseprite";
    draw_text_transformed(530, 30, live, 1.3, 1.3, 0);
    if (d.folder != "") draw_text_transformed(530, 56, d.folder, 1, 1, 0);
    if (d.reloads > 0) draw_text_transformed(530, 80, d.said + " (" + string(d.reloads) + ")", 1.3, 1.3, 0);
    draw_text_transformed(530, 120, "Walk: arrows, A/D, or hold a side", 1.2, 1.2, 0);
    // every tag, playing
    for (i = 0; i < array_length(d.minis); i++) {
        var mx = 760 + i * 130;
        draw_sprite_ext(spr, aseprite_player_frame(d.minis[i]), mx, 330, 3, 3, 0, c_white, 1);
        draw_set_halign(fa_center);
        draw_text(mx, 346, d.minis[i].tag);
        draw_set_halign(fa_left);
    }
    // buttons
    var labels = [["attack", "Space"], ["hurt", "J"], ["palette", "P"], ["hat", "H"], ["hit box", "B"]];
    for (i = 0; i < array_length(labels); i++) demo_button(40 + i * 244, 590, 220, 100, labels[i][0], labels[i][1]);
}
