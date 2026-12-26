const std = @import("std");

/// Whether anyone sees the video. The compositor asks for the next picture as
/// soon as one is on screen, but only about once a second, or never, while the
/// window is out of sight, as on another workspace.
const Visibility = @This();

/// Seconds a compositor that shows the window never takes to ask.
const patience = 0.5;

seen: bool = true,
/// While it isn't: since when.
unseen_since: f64 = 0,
unasked_since: ?f64 = null,
/// The compositor has said of a picture that it was on screen, so it means
/// something when it says that of none.
tells: bool = false,
/// One was on screen, and still the next isn't asked for.
doubtful: bool = false,

/// What to ask the compositor along with a picture.
pub const Questions = struct {
    next: bool,
    shown: bool,
};

pub fn gave(v: *Visibility, now: f64) Questions {
    const at = v.unasked_since orelse {
        v.unasked_since = now;
        return .{ .next = true, .shown = !v.seen or !v.tells };
    };
    const was_seen = v.seen;
    if (now - at > patience) v.lose(at);
    return .{ .next = false, .shown = was_seen and !v.seen };
}

pub fn asked(v: *Visibility, now: f64) void {
    const at = v.unasked_since orelse now;
    v.unasked_since = null;
    v.doubtful = false;
    if (now - at > patience) v.lose(at) else v.seen = true;
}

/// A picture was on screen: a compositor may show the window and be slow to
/// ask, or never do.
pub fn shown(v: *Visibility, now: f64) void {
    v.tells = true;
    v.renew(now);
    v.doubtful = !v.seen and v.unasked_since != null;
}

fn lose(v: *Visibility, at: f64) void {
    if (v.seen) v.unseen_since = at;
    v.seen = false;
}

/// What goes by how long nobody saw it begins anew.
pub fn renew(v: *Visibility, now: f64) void {
    v.unseen_since = now;
}

/// Seconds nobody has seen it for certain.
pub fn unseenFor(v: *const Visibility, now: f64) f64 {
    return if (v.seen or v.doubtful or !v.tells) 0 else now - v.unseen_since;
}

test "a window is seen while its pictures are asked for at once" {
    const expect = std.testing.expect;
    var v: Visibility = .{};
    try expect(v.gave(1).next);
    v.asked(1.02);
    try expect(v.gave(1.04).next and !v.gave(1.06).next);
    try expect(v.seen);
    // On another workspace: pictures pile up, and one is asked for in a second.
    try expect(!v.gave(1.6).next and !v.seen);
    v.asked(2.04);
    try expect(!v.seen);
    // Back: the picture then drawn is asked after at once.
    try expect(v.gave(2.05).next);
    v.asked(2.07);
    try expect(v.seen);
}

test "how long nobody saw it counts from the first picture nobody asked after" {
    const expectEqual = std.testing.expectEqual;
    var v: Visibility = .{ .tells = true };
    _ = v.gave(1);
    try expectEqual(0, v.unseenFor(1.4));
    _ = v.gave(2);
    try expectEqual(1, v.unseenFor(2));
    v.asked(3);
    _ = v.gave(3);
    v.asked(4);
    try expectEqual(8, v.unseenFor(9));

    _ = v.gave(10);
    v.asked(10.02);
    try expectEqual(0, v.unseenFor(11));
}

/// A compositor, and a film of 24 pictures a second given to it as `Layer`
/// does.
const Compositor = struct {
    v: Visibility = .{},
    now: f64 = 0,
    asks: ?f64 = null,
    says_shown: ?f64 = null,
    /// The longest nobody was thought to have seen it.
    longest: f64 = 0,

    const Way = struct {
        /// Seconds until it asks for the next picture. Null: it never does.
        asks_after: ?f64,
        /// Whether it says that a picture was on screen.
        tells: bool,
    };

    const showing: Way = .{ .asks_after = 1.0 / 60.0, .tells = true };

    fn play(c: *Compositor, seconds: f64, way: Way) f64 {
        const until = c.now + seconds;
        c.longest = 0;
        // What it was asked while it did otherwise is answered in the new way.
        if (c.v.unasked_since != null and way.asks_after != null) c.asks = @max(c.now, c.v.unasked_since.? + way.asks_after.?);
        var next_picture = c.now;
        while (c.now < until) : (c.now += 1.0 / 120.0) {
            var give = false;
            if (c.says_shown) |at| if (at <= c.now) {
                c.says_shown = null;
                c.v.shown(c.now);
            };
            if (c.asks) |at| if (at <= c.now) {
                c.asks = null;
                c.v.asked(c.now);
                give = !c.v.seen;
            };
            if (c.now >= next_picture) {
                next_picture += 1.0 / 24.0;
                give = give or c.v.seen;
            }
            if (give) {
                const questions = c.v.gave(c.now);
                if (questions.next) c.asks = if (way.asks_after) |after| c.now + after else null;
                if (questions.shown and way.tells) c.says_shown = c.now + 1.0 / 60.0;
            }
            c.longest = @max(c.longest, c.v.unseenFor(c.now));
        }
        return c.longest;
    }
};

test "a window is out of sight only on a compositor that surely doesn't show it" {
    const expect = std.testing.expect;
    const Case = struct { Compositor.Way, enum { hidden, shown } };
    for ([_]Case{
        .{ Compositor.showing, .shown },
        .{ .{ .asks_after = null, .tells = false }, .hidden },
        .{ .{ .asks_after = 1, .tells = false }, .hidden },
        // Slow, or in an overview that is drawn now and then.
        .{ .{ .asks_after = 1, .tells = true }, .shown },
        .{ .{ .asks_after = 5, .tells = true }, .shown },
        .{ .{ .asks_after = null, .tells = true }, .shown },
        // As fast as ever, though covered.
        .{ .{ .asks_after = 1.0 / 60.0, .tells = false }, .shown },
    }) |case| {
        var c: Compositor = .{};
        try expect(c.play(3, Compositor.showing) == 0);
        const longest = c.play(60, case[0]);
        try expect(if (case[1] == .hidden) longest > 58 else longest < 6);

        _ = c.play(1, Compositor.showing);
        try expect(c.v.seen and c.play(10, Compositor.showing) == 0);
    }
}

test "a compositor that never says what was on screen isn't trusted to hide the window" {
    for ([_]?f64{ null, 1 }) |asks_after| {
        var c: Compositor = .{};
        _ = c.play(3, .{ .asks_after = 1.0 / 60.0, .tells = false });
        try std.testing.expectEqual(0, c.play(60, .{ .asks_after = asks_after, .tells = false }));
        try std.testing.expect(!c.v.seen);
    }
}

test "a window that was never in sight isn't trusted either, until it was" {
    var c: Compositor = .{};
    try std.testing.expectEqual(0, c.play(60, .{ .asks_after = 1, .tells = false }));
    _ = c.play(2, Compositor.showing);
    try std.testing.expect(c.play(60, .{ .asks_after = 1, .tells = false }) > 58);
}

test "a window whose size changes counts as seen until then" {
    var c: Compositor = .{};
    _ = c.play(3, Compositor.showing);
    _ = c.play(20, .{ .asks_after = 1, .tells = false });
    c.v.renew(c.now);
    try std.testing.expect(c.play(5, .{ .asks_after = 1, .tells = false }) < 5.1);
}

test "a paused picture may stay up for as long as it likes" {
    var v: Visibility = .{};
    try std.testing.expect(v.gave(1).next);
    v.asked(1.02);
    try std.testing.expect(v.gave(100).next);
    try std.testing.expect(v.seen);
}
