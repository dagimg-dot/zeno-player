const std = @import("std");
const power = @import("../root.zig");

pub fn obey(io: std.Io, order: power.Order) power.Answer {
    const move = switch (order) {
        .go => |move| move,
        .ask, .warn => return .yes,
        .run => unreachable,
    };
    return if (succeeds(io, switch (move) {
        .sleep => &.{ "/usr/bin/pmset", "sleepnow" },
        // As from the Apple menu: apps with unsaved work can still stop it.
        .shut_down => &.{ "/usr/bin/osascript", "-e", "tell application \"System Events\" to shut down" },
    })) .yes else .no;
}

fn succeeds(io: std.Io, argv: []const []const u8) bool {
    var child = std.process.spawn(io, .{ .argv = argv, .stdin = .ignore, .stdout = .ignore, .stderr = .ignore }) catch return false;
    const term = child.wait(io) catch return false;
    return term == .exited and term.exited == 0;
}
