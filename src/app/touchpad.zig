//! What two fingers sliding on a touchpad do: the volume, or the place in the
//! file.
const std = @import("std");
const core = @import("zeno-core");
const State = @import("State.zig");

/// Seconds the fingers are still before the very picture they are at is shown.
const rest = 0.15;
/// Seconds of that after which they may set out another way without lifting.
const long_rest = 0.6;
/// Seconds kept from the end, so that going too far doesn't open the next file.
const short_of_end = 1;

pub const Fingers = struct {
    /// How far they went, in points.
    right: f32,
    up: f32,
    lifted: bool,
    /// What the pointer is on.
    over: core.Swipe.Over,
    /// How wide the seek bar is, in points.
    bar: f32,
};

pub fn slide(s: *State, fingers: Fingers, now: f64) void {
    const o = &s.overlay;
    if (o.locked) return;
    if (o.swipe) |swipe| if (now - swipe.moved_at > long_rest) {
        arrive(s);
        o.swipe = null;
    };
    if (o.swipe == null) o.swipe = .{
        .over = fingers.over,
        // A menu is in front, or the bar is held already.
        .what = if (o.menuOpen() or o.seeking != null) .nothing else null,
        .moved_at = now,
    };
    const swipe = &o.swipe.?;
    const settled = swipe.what != null;
    const points = swipe.slide(fingers.right, fingers.up, now);
    if (swipe.what) |what| switch (what) {
        .volume => {
            // mpv answers in its own time, with what it was a moment ago.
            if (!settled) swipe.at = s.player.volume;
            swipe.at = std.math.clamp(swipe.at + core.Swipe.volume(points), 0, 100);
            if (points != 0) s.playback.setVolume(swipe.at);
        },
        .seek => if (points != 0) seek(s, swipe.seconds(points, s.player.duration, fingers.bar)),
        .nothing => {},
    };
    if (fingers.lifted) {
        arrive(s);
        o.swipe = null;
    }
}

fn seek(s: *State, seconds: f64) void {
    const length = s.player.duration;
    if (length <= 0) return;
    const swipe = &s.overlay.swipe.?;
    if (s.overlay.seeking == null) {
        swipe.from = s.player.time;
        swipe.at = s.player.time;
    }
    swipe.at = std.math.clamp(swipe.at + seconds, 0, @max(0, length - short_of_end));
    s.overlay.seeking = @floatCast(swipe.at / length);
    s.playback.scrub(swipe.from, swipe.at);
}

/// To be asked in every frame. Seconds until it has to be asked again, when
/// that is not to wait for something to move.
pub fn settle(s: *State, now: f64) ?f64 {
    const swipe = s.overlay.swipe orelse return null;
    if (!s.overlay.swiping()) return null;
    const left = swipe.moved_at + rest - now;
    if (left > 0) return left;
    arrive(s);
    return null;
}

fn arrive(s: *State) void {
    if (!s.overlay.swiping()) return;
    s.playback.settle(s.overlay.swipe.?.at);
    s.overlay.seeking = null;
}
