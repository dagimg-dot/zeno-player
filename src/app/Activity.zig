const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Player = @import("zeno-player").Player;

/// When the controls show and when the window needs drawing: they hide once
/// the pointer has rested a while during playback, and mpv's news, which
/// comes with every picture, asks for a frame only when it shows.
const Activity = @This();

/// Seconds the controls stay after the pointer last moved.
const hide_after = 2.5;

io: std.Io,
mouse: nanoui.ui.Point = .{},
moved_at: f64 = 0,
/// Keeps the controls up, for measuring their cost.
pinned: bool = false,
controls_drawn: bool = true,
drawn: Seen = .{},

const Seen = struct {
    step: i64 = -1,
    paused: bool = false,
    muted: bool = false,
    open: bool = false,
    loading: bool = false,
    ended: bool = false,
    volume: f64 = 0,
    duration: f64 = 0,
    tracks: ?[*]const core.Track = null,
    chapters: ?[*]const core.Chapter = null,

    fn of(p: *const Player) Seen {
        return .{
            .step = @intFromFloat(@floor(p.time / stepLength(p.duration))),
            .paused = p.paused,
            .muted = p.muted,
            .open = p.open,
            .loading = p.loading,
            .ended = p.ended,
            .volume = p.volume,
            .duration = p.duration,
            .tracks = p.tracks.ptr,
            .chapters = p.chapters.ptr,
        };
    }
};

/// How far playback goes between frames of the seek bar: about a point on a
/// bar a thousand points long, at most a second so that the clock keeps up.
fn stepLength(duration: f64) f64 {
    return std.math.clamp(duration / 1000, 0.1, 1);
}

pub fn stir(a: *Activity) void {
    a.moved_at = system.clock.now(a.io);
}

pub fn pointer(a: *Activity, at: nanoui.ui.Point) void {
    if (at.x == a.mouse.x and at.y == a.mouse.y) return;
    a.mouse = at;
    a.stir();
}

pub fn left(a: *const Activity) f64 {
    return @max(0, hide_after - (system.clock.now(a.io) - a.moved_at));
}

pub fn drew(a: *Activity, p: *const Player, controls: bool) void {
    a.drawn = .of(p);
    a.controls_drawn = controls;
}

pub fn shows(a: *const Activity, p: *const Player) bool {
    var now: Seen = .of(p);
    if (!a.controls_drawn) now.step = a.drawn.step;
    return !std.meta.eql(now, a.drawn);
}
