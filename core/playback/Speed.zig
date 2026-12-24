const std = @import("std");

const Speed = @This();

/// 10 is the usual speed.
tenths: u8 = 10,

pub const usual: Speed = .{};
const slowest = 2;
const fastest = 40;

pub fn faster(s: Speed, tenths: i32) Speed {
    return .{ .tenths = @intCast(std.math.clamp(@as(i32, s.tenths) + tenths, slowest, fastest)) };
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
