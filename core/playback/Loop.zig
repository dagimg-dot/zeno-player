const std = @import("std");

const Loop = @This();

from: ?f64 = null,
to: ?f64 = null,

pub fn begin(loop: Loop, time: f64) Loop {
    return .{ .from = time, .to = if (loop.to) |to| if (to > time) to else null else null };
}

pub fn end(loop: Loop, time: f64) Loop {
    const from = loop.from orelse 0;
    if (time == from) return loop;
    return .{ .from = @min(from, time), .to = @max(from, time) };
}

pub fn active(loop: Loop) bool {
    return loop.from != null and loop.to != null;
}

test "a loop is always a stretch forward" {
    const none: Loop = .{};
    try std.testing.expect(!none.begin(10).active());
    try std.testing.expectEqual(Loop{ .from = 10, .to = 20 }, none.begin(10).end(20));
    try std.testing.expectEqual(Loop{ .from = 4, .to = 10 }, none.begin(10).end(4));
    try std.testing.expectEqual(Loop{ .from = 0, .to = 7 }, none.end(7));
    try std.testing.expectEqual(Loop{ .from = 30, .to = null }, (Loop{ .from = 10, .to = 20 }).begin(30));
    try std.testing.expectEqual(Loop{ .from = 10, .to = null }, none.begin(10).end(10));
}
