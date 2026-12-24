const std = @import("std");

/// Whether anyone sees the video. The compositor asks for the next picture as
/// soon as one is on screen, but only about once a second while the window is
/// out of sight, as on another workspace.
const Visibility = @This();

/// Seconds a compositor that shows the window never takes to ask.
const patience = 0.5;

seen: bool = true,
unasked_since: ?f64 = null,

/// A picture was given to the compositor. True when it is to be told to ask
/// for the next.
pub fn gave(v: *Visibility, now: f64) bool {
    const at = v.unasked_since orelse {
        v.unasked_since = now;
        return true;
    };
    if (now - at > patience) v.seen = false;
    return false;
}

pub fn asked(v: *Visibility, now: f64) void {
    v.seen = now - (v.unasked_since orelse now) <= patience;
    v.unasked_since = null;
}

test "a window is seen while its pictures are asked for at once" {
    const expect = std.testing.expect;
    var v: Visibility = .{};
    try expect(v.gave(1));
    v.asked(1.02);
    try expect(v.gave(1.04) and !v.gave(1.06));
    try expect(v.seen);
    // On another workspace: pictures pile up, and one is asked for in a second.
    try expect(!v.gave(1.6) and !v.seen);
    v.asked(2.04);
    try expect(!v.seen);
    // Back: the picture then drawn is asked after at once.
    try expect(v.gave(2.05));
    v.asked(2.07);
    try expect(v.seen);
}

test "a paused picture may stay up for as long as it likes" {
    var v: Visibility = .{};
    try std.testing.expect(v.gave(1));
    v.asked(1.02);
    try std.testing.expect(v.gave(100));
    try std.testing.expect(v.seen);
}
