const std = @import("std");

/// Whether anyone sees the video. The compositor asks for the next picture as
/// soon as one is on screen, but only about once a second while the window is
/// out of sight, as on another workspace.
const Visibility = @This();

/// Seconds a compositor that shows the window never takes to ask.
const patience = 0.5;

seen: bool = true,
/// While it isn't: since when.
unseen_since: f64 = 0,
unasked_since: ?f64 = null,

/// A picture was given to the compositor. True when it is to be told to ask
/// for the next.
pub fn gave(v: *Visibility, now: f64) bool {
    const at = v.unasked_since orelse {
        v.unasked_since = now;
        return true;
    };
    if (now - at > patience) v.lose(at);
    return false;
}

pub fn asked(v: *Visibility, now: f64) void {
    const at = v.unasked_since orelse now;
    v.unasked_since = null;
    if (now - at > patience) v.lose(at) else v.seen = true;
}

fn lose(v: *Visibility, at: f64) void {
    if (v.seen) v.unseen_since = at;
    v.seen = false;
}

/// It was on screen after all, on a compositor slow to ask, or is to change
/// before it is seen: what goes by how long nobody saw it begins anew.
pub fn renew(v: *Visibility, now: f64) void {
    v.unseen_since = now;
}

/// Seconds nobody has seen it.
pub fn unseenFor(v: *const Visibility, now: f64) f64 {
    return if (v.seen) 0 else now - v.unseen_since;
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

test "how long nobody saw it counts from the first picture nobody asked after" {
    const expectEqual = std.testing.expectEqual;
    var v: Visibility = .{};
    _ = v.gave(1);
    try expectEqual(0, v.unseenFor(1.4));
    _ = v.gave(2);
    try expectEqual(1, v.unseenFor(2));
    v.asked(3);
    _ = v.gave(3);
    v.asked(4);
    try expectEqual(8, v.unseenFor(9));
    v.renew(9);
    try expectEqual(1, v.unseenFor(10));

    _ = v.gave(10);
    v.asked(10.02);
    try expectEqual(0, v.unseenFor(11));
}

test "a compositor that shows the window but asks every second isn't one that hides it" {
    var v: Visibility = .{};
    var now: f64 = 0;
    while (now < 60) : (now += 1) {
        _ = v.gave(now);
        if (!v.seen) v.renew(now + 0.1);
        try std.testing.expect(v.unseenFor(now + 1) <= 2);
        v.asked(now + 1);
    }
}

test "a paused picture may stay up for as long as it likes" {
    var v: Visibility = .{};
    try std.testing.expect(v.gave(1));
    v.asked(1.02);
    try std.testing.expect(v.gave(100));
    try std.testing.expect(v.seen);
}
