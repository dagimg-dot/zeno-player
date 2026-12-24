const std = @import("std");

/// Text of at most `capacity` bytes, kept in place. What is longer is cut
/// after a whole character.
pub fn Text(comptime capacity: u8) type {
    return struct {
        buf: [capacity]u8 = undefined,
        len: u8 = 0,

        const Self = @This();

        pub fn init(text: []const u8) Self {
            var t: Self = .{};
            t.set(text);
            return t;
        }

        pub fn set(t: *Self, text: []const u8) void {
            var n = @min(text.len, capacity);
            while (n > 0 and n < text.len and text[n] & 0xc0 == 0x80) n -= 1;
            @memcpy(t.buf[0..n], text[0..n]);
            t.len = @intCast(n);
        }

        pub fn slice(t: *const Self) []const u8 {
            return t.buf[0..t.len];
        }
    };
}

test "text too long is cut between two characters" {
    try std.testing.expectEqualStrings("Zeno", Text(4).init("Zeno Player").slice());
    try std.testing.expectEqualStrings("ፊ", Text(5).init("ፊልም").slice());
}
