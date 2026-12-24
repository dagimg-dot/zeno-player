const std = @import("std");

/// A word on screen about what a key just did, gone after a moment. Its time
/// runs from the frame that first shows it.
const Message = @This();

const seconds = 1.6;

/// Room for the longest file name with a few words round it.
buf: [512]u8 = undefined,
len: usize = 0,
until: ?f64 = null,

pub fn set(m: *Message, comptime fmt: []const u8, args: anytype) void {
    const text = std.fmt.bufPrint(&m.buf, fmt, args) catch return;
    m.len = text.len;
    m.until = null;
}

pub fn slice(m: *const Message) []const u8 {
    return m.buf[0..m.len];
}

/// Seconds it still has to show at `now`.
pub fn left(m: *Message, now: f64) f64 {
    if (m.len == 0) return 0;
    if (m.until == null) m.until = now + seconds;
    return @max(0, m.until.? - now);
}

test "a message lasts from when it is first seen, and a new one starts over" {
    var m: Message = .{};
    try std.testing.expectEqual(0, m.left(5));
    m.set("Volume {d}%", .{60});
    try std.testing.expect(m.left(100) > 0);
    try std.testing.expect(m.left(101) > 0);
    try std.testing.expectEqual(0, m.left(102));
    try std.testing.expectEqualStrings("Volume 60%", m.slice());
    m.set("Volume 65%", .{});
    try std.testing.expect(m.left(102) > 0);
}
