const std = @import("std");

pub const Option = struct { [:0]const u8, [:0]const u8 };

pub const Buffer = [16]u8;

/// For values known to fit: a few digits, or a colour.
pub fn value(buf: *Buffer, comptime fmt: []const u8, args: anytype) [:0]const u8 {
    return std.fmt.bufPrintSentinel(buf, fmt, args, 0) catch unreachable;
}
