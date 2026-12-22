// Playing an animation the way Aseprite does: each frame for its own time, tags forward, in reverse or ping-pong, with repeats.

/// Makes a player for a file: it plays a tag (or the whole animation) and draws the current frame.
/// options (all optional):
///   loop: true / false     true: play for ever; false: play as many times as the tag says, then stop (a tag with no repeats
///                          set plays once; ping-pong goes once each way). Default: as many as the tag says, for ever when it says 0.
///   speed: 1               how fast (2 = twice as fast)
///   on_frame: function(player, frame)    called when the frame changes
///   on_finish: function(player)          called when the animation stops by itself
/// @param {Struct} ase
/// @param {String|Undefined} [tag]   a tag's name, or undefined for every frame
/// @param {Struct} [options]
/// @returns {Struct}
function aseprite_player(ase, tag = undefined, options = {}) {
    var p = { ase: ase, tag: undefined, frame: 0, time: 0, playing: true, finished: false, speed: 1, loop: undefined, passes: 1, forward: true,
              on_frame: undefined, on_finish: undefined, from: 0, to: 0, direction: "forward", repeats: 0 };
    if (options[$ "loop"] != undefined) p.loop = options[$ "loop"];
    if (options[$ "speed"] != undefined) p.speed = options[$ "speed"];
    p.on_frame = options[$ "on_frame"];
    p.on_finish = options[$ "on_finish"];
    aseprite_player_play(p, tag, true);
    return p;
}

/// Starts a tag (or every frame, with undefined). When the player already plays that tag and restart is false, it goes on.
/// @param {Struct} player
/// @param {String|Undefined} tag
/// @param {Bool} [restart]
function aseprite_player_play(player, tag, restart = true) {
    var ase = player.ase, t = is_string(tag) ? aseprite_tag(ase, tag) : undefined;
    if (!restart && player.tag == tag && player.playing && !player.finished) return;
    player.tag = (t == undefined) ? undefined : tag;
    if (t == undefined) {
        player.from = 0;
        player.to = max(0, ase.frame_count - 1);
        player.direction = "forward";
        player.repeats = 0;
    }
    else {
        player.from = t.from;
        player.to = t.to;
        player.direction = t.direction;
        player.repeats = t.repeats;
    }
    player.forward = player.direction == "forward" || player.direction == "pingpong";
    player.frame = player.forward ? player.from : player.to;
    player.time = 0;
    player.passes = 1;
    player.playing = true;
    player.finished = false;
}

/// @ignore How many passes the tag plays; infinity for ever.
function __aseprite_player_passes(player) {
    var rep = player.repeats;
    if (player.loop == true) return infinity;
    if (rep == 0) {
        if (player.loop == false) return (player.direction == "pingpong" || player.direction == "pingpong_reverse") ? 2 : 1;
        return infinity;
    }
    return rep;
}

/// Moves the player on by `ms` milliseconds (default: the time since the last step, from delta_time, times the speed).
/// Gives back true when the frame changed.
/// @param {Struct} player
/// @param {Real} [ms]
/// @returns {Bool}
function aseprite_player_step(player, ms = undefined) {
    var ase = player.ase, d, changed = false, guard = 0;
    if (!player.playing || player.finished || ase.frame_count == 0) return false;
    if (ms == undefined) ms = delta_time / 1000 * player.speed;
    // the file may have changed (live reload): stay inside it
    if (player.to >= ase.frame_count) aseprite_player_play(player, player.tag, true);
    player.time += ms;
    while (guard < 100000) {
        guard++;
        d = max(1, aseprite_frame_duration(ase, player.frame));
        if (player.time < d) break;
        player.time -= d;
        if (!__aseprite_player_next(player)) {
            player.time = 0;
            break;
        }
        changed = true;
        if (player.on_frame != undefined) player.on_frame(player, player.frame);
    }
    if (player.finished && player.on_finish != undefined) player.on_finish(player);
    return changed;
}

/// @ignore Goes to the next frame. False when the animation has ended.
function __aseprite_player_next(player) {
    var a = player.from, b = player.to, pingpong = player.direction == "pingpong" || player.direction == "pingpong_reverse";
    var last = player.forward ? b : a;
    if (player.frame != last) {
        player.frame += player.forward ? 1 : -1;
        return true;
    }
    if (player.passes >= __aseprite_player_passes(player)) {
        player.finished = true;
        player.playing = false;
        return false;
    }
    player.passes++;
    if (pingpong) {
        player.forward = !player.forward;
        if (a != b) player.frame += player.forward ? 1 : -1;
    }
    else {
        player.frame = player.forward ? a : b;
    }
    return true;
}

/// The frame of the file the player shows now.
/// @param {Struct} player
/// @returns {Real}
function aseprite_player_frame(player) {
    return player.frame;
}

/// True when the animation has stopped by itself (it never does when it plays for ever).
/// @param {Struct} player
/// @returns {Bool}
function aseprite_player_finished(player) {
    return player.finished;
}

/// Pauses or goes on.
/// @param {Struct} player
/// @param {Bool} paused
function aseprite_player_pause(player, paused) {
    if (!player.finished) player.playing = !paused;
}

/// Sets how fast the player goes (1 = as in the file).
/// @param {Struct} player
/// @param {Real} speed
function aseprite_player_set_speed(player, speed) {
    player.speed = speed;
}

/// Draws the player's frame at x, y around the file's origin.
/// @param {Struct} player
/// @param {Real} x
/// @param {Real} y
/// @param {Real} [xscale]
/// @param {Real} [yscale]
/// @param {Real} [angle]
/// @param {Constant.Color} [colour]
/// @param {Real} [alpha]
function aseprite_player_draw(player, x, y, xscale = 1, yscale = 1, angle = 0, colour = c_white, alpha = 1) {
    aseprite_draw(player.ase, player.frame, x, y, xscale, yscale, angle, colour, alpha);
}

/// The frames a tag plays, in order: at most `count` of them. For tests and tools.
/// @param {Struct} ase
/// @param {String|Undefined} tag
/// @param {Real} count
/// @param {Struct} [options]   loop, as aseprite_player
/// @returns {Array<Real>}
function aseprite_tag_frames(ase, tag, count, options = {}) {
    var p = aseprite_player(ase, tag, options), out = [];
    repeat (count) {
        array_push(out, p.frame);
        if (!__aseprite_player_next(p)) break;
    }
    return out;
}
