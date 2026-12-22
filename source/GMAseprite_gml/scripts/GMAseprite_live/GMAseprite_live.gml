// Live reload: when the artist saves in Aseprite, the running game shows the change. Desktop only (Windows, macOS, Linux).

/// Turns live reload on or off for every file loaded with aseprite_load from now on (and those already loaded, when turning on).
/// folder: where the artist's files are. Default: when the game runs from GameMaker's IDE, the project's datafiles folder
/// (so "hero.aseprite" in the included files is watched where Aseprite saves it); otherwise where the game reads them.
/// The game must be allowed to read that folder: in Game Options, tick "Disable file system sandbox" for each desktop platform.
/// Gives back the folder it watches, or "" when live reload can't work here (browsers, phones, consoles).
/// @param {Bool} [enable]
/// @param {String} [folder]
/// @returns {String}
function aseprite_live(enable = true, folder = undefined) {
    var st = __aseprite_state(), i;
    st.live = enable && __aseprite_live_possible();
    if (!st.live) {
        st.live_folder = undefined;
        if (st.timer != undefined && array_length(st.watched) == 0) {
            time_source_destroy(st.timer);
            st.timer = undefined;
        }
        return "";
    }
    if (folder == undefined) {
        if (GM_build_type == "run") folder = filename_dir(GM_project_filename) + "/datafiles/";
        else folder = "";
    }
    if (folder != "" && string_char_at(folder, string_length(folder)) != "/" && string_char_at(folder, string_length(folder)) != "\\") folder += "/";
    st.live_folder = folder;
    __aseprite_timer();
    return folder;
}

/// @ignore Checks the watched files four times a second.
function __aseprite_timer() {
    var st = __aseprite_state();
    if (st.timer != undefined) return;
    st.timer = time_source_create(time_source_global, 0.25, time_source_units_seconds, function() { aseprite_live_check(); }, [], -1);
    time_source_start(st.timer);
}

/// @ignore Desktop and not a browser.
function __aseprite_live_possible() {
    return os_browser == browser_not_a_browser && (os_type == os_windows || os_type == os_macosx || os_type == os_linux);
}

/// @ignore Where a loaded file is read from for live reload.
function __aseprite_live_path(ase) {
    var st = __aseprite_state(), p = ase.path;
    if (st.live_folder == undefined || st.live_folder == "") return p;
    // absolute paths stay as they are
    if (string_char_at(p, 1) == "/" || string_char_at(p, 2) == ":") return p;
    return st.live_folder + p;
}

/// @ignore Starts watching a file.
function __aseprite_watch(ase) {
    var st = __aseprite_state(), i;
    if (!__aseprite_live_possible()) return;
    for (i = 0; i < array_length(st.watched); i++) if (st.watched[i].ase == ase) return;
    array_push(st.watched, { ase: ase, md5: __aseprite_file_md5(__aseprite_live_path(ase)), failed: "" });
    __aseprite_timer();
}

/// @ignore Stops watching a file.
function __aseprite_unwatch(ase) {
    var st = __aseprite_state(), i;
    for (i = array_length(st.watched) - 1; i >= 0; i--) if (st.watched[i].ase == ase) array_delete(st.watched, i, 1);
}

/// @ignore The MD5 of a file, or "" when it can't be read.
function __aseprite_file_md5(path) {
    var b, m;
    if (!file_exists(path)) return "";
    b = buffer_load(path);
    if (b < 0 || !buffer_exists(b)) return "";
    m = buffer_get_size(b) > 0 ? buffer_md5(b, 0, buffer_get_size(b)) : "empty";
    buffer_delete(b);
    return m;
}

/// Calls `callback(ase)` after live reload has read a new version of the file (for example to make your own things again).
/// @param {Struct} ase
/// @param {Function} callback
function aseprite_on_reload(ase, callback) {
    array_push(ase.__on_reload, callback);
}

/// Checks the watched files now (live reload does this four times a second by itself). Gives back how many were reloaded.
/// @returns {Real}
function aseprite_live_check() {
    var st = __aseprite_state(), i, w, path, m, n = 0;
    for (i = 0; i < array_length(st.watched); i++) {
        w = st.watched[i];
        path = __aseprite_live_path(w.ase);
        m = __aseprite_file_md5(path);
        if (m == "" || m == w.md5 || m == w.failed) continue;
        if (aseprite_reload(w.ase, path)) {
            w.md5 = m;
            w.failed = "";
            n++;
        }
        else {
            // half written, perhaps: try again when it changes again
            w.failed = m;
        }
    }
    return n;
}

/// Reads the file again into the same AsepriteFile (or from another path), and gives every sprite made from it with
/// aseprite_sprite and aseprite_slice_sprite the new pictures (same sprite index). Players go on with the new frames.
/// Gives back false, and changes nothing, when the file can't be read (aseprite_error() says why).
/// @param {Struct} ase
/// @param {String} [path]
/// @returns {Bool}
function aseprite_reload(ase, path = undefined) {
    var st = __aseprite_state(), b, fresh, r, names, i, m, spr;
    if (path == undefined) path = __aseprite_live_path(ase);
    st.error = "";
    if (!file_exists(path)) { st.error = "no file " + path; return false; }
    b = buffer_load(path);
    if (b < 0 || !buffer_exists(b)) { st.error = "can't read " + path; return false; }
    fresh = __aseprite_new(ase.path);
    r = __aseprite_parse(b, fresh);
    buffer_delete(b);
    if (is_string(r)) {
        __aseprite_free_data(fresh);
        st.error = path + ": " + r;
        return false;
    }
    // the same struct gets the new contents, so everything that holds it sees them
    __aseprite_free_data(ase);
    names = ["width", "height", "depth", "color_mode", "frame_count", "frames", "layers", "tags", "slices", "tilesets", "palette", "user_data",
             "transparent_index", "grid", "pixel_ratio", "compose_groups", "color_profile", "external_files", "warnings",
             "__cels", "__palettes", "__tilesets", "__external", "__flags", "__opacity_valid"];
    for (i = 0; i < array_length(names); i++) ase[$ names[i]] = fresh[$ names[i]];
    __aseprite_set_origin(ase);
    if (ase.__cache >= 0 && sprite_exists(ase.__cache)) {
        spr = __aseprite_make_sprite(ase, {}, [0, 0, ase.width, ase.height], ase.origin_x, ase.origin_y);
        if (spr >= 0) { sprite_assign(ase.__cache, spr); sprite_delete(spr); }
    }
    for (i = 0; i < array_length(ase.__made); i++) {
        m = ase.__made[i];
        if (!sprite_exists(m.sprite)) continue;
        spr = m.slice == undefined ? __aseprite_sprite_now(ase, m.options) : __aseprite_slice_sprite_now(ase, m.slice, m.frame, m.options);
        if (spr >= 0) {
            sprite_assign(m.sprite, spr);
            sprite_delete(spr);
        }
    }
    for (i = 0; i < array_length(ase.__on_reload); i++) ase.__on_reload[i](ase);
    return true;
}
