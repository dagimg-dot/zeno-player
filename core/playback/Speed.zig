const std = @import("std");

const Speed = @This();

/// 10 is the usual speed.
tenths: u8 = 10,

pub const usual: Speed = .{};
pub const slowest: Speed = .{ .tenths = 2 };
pub const fastest: Speed = .{ .tenths = 40 };

pub fn faster(s: Speed, tenths: i32) Speed {
    return .{ .tenths = @intCast(std.math.clamp(@as(i32, s.tenths) + tenths, slowest.tenths, fastest.tenths)) };
}

/// The nearest there is to so many times the usual speed.
pub fn nearest(times: f64) Speed {
    return .{ .tenths = @intFromFloat(@round(std.math.clamp(times, slowest.rate(), fastest.rate()) * 10)) };
}

/// Times the usual speed.
pub fn rate(s: Speed) f64 {
    return @as(f64, @floatFromInt(s.tenths)) / 10;
}

pub fn isUsual(s: Speed) bool {
    return s.tenths == usual.tenths;
}

pub fn format(s: Speed, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.print("{d}.{d}", .{ s.tenths / 10, s.tenths % 10 });
}

test "speed stays within what can be followed" {
    var buf: [8]u8 = undefined;
    try std.testing.expectEqualStrings("1.5", try std.fmt.bufPrint(&buf, "{f}", .{usual.faster(5)}));
    try std.testing.expectEqualStrings("0.2", try std.fmt.bufPrint(&buf, "{f}", .{usual.faster(-90)}));
    try std.testing.expectEqualStrings("4.0", try std.fmt.bufPrint(&buf, "{f}", .{usual.faster(90)}));
}

test "any speed asked for finds the nearest there is" {
    try std.testing.expectEqual(1.3, nearest(1.27).rate());
    try std.testing.expectEqual(slowest, nearest(0.01));
    try std.testing.expectEqual(fastest, nearest(1e9));
}
