const std = @import("std");

const Chapter = @This();

time: f64,
title: []const u8 = "",

/// Going back within this many seconds of a chapter's start goes to the one before.
const near_start = 3;

pub fn at(list: []const Chapter, time: f64) ?usize {
    var found: ?usize = null;
    // A seek may land a hair before the time asked for.
    for (list, 0..) |ch, i| if (ch.time <= time + 0.05) {
        found = i;
    };
    return found;
}

pub fn next(list: []const Chapter, time: f64) ?usize {
    const i = if (at(list, time)) |i| i + 1 else 0;
    return if (i < list.len) i else null;
}

pub fn previous(list: []const Chapter, time: f64) ?usize {
    const i = at(list, time) orelse return null;
    return if (time - list[i].time > near_start) i else i -| 1;
}

test "going forward and back among chapters" {
    const list = [_]Chapter{ .{ .time = 0 }, .{ .time = 60 }, .{ .time = 130 } };
    try std.testing.expectEqual(1, at(&list, 59.98).?);
    try std.testing.expectEqual(1, next(&list, 10).?);
    try std.testing.expectEqual(null, next(&list, 150));
    try std.testing.expectEqual(1, previous(&list, 100).?);
    try std.testing.expectEqual(0, previous(&list, 61).?);
    try std.testing.expectEqual(0, previous(&list, 1).?);
    try std.testing.expectEqual(null, at(&.{}, 5));
    try std.testing.expectEqual(null, previous(&.{}, 5));
}
