const std = @import("std");

/// Writes `seconds` with the hour when a file of `length` seconds has one, so
/// that a position is as wide as its file's length.
pub fn write(buf: *[16]u8, seconds: f64, length: f64) []const u8 {
    const whole: u64 = if (std.math.isFinite(seconds)) @intFromFloat(std.math.clamp(seconds, 0, 99 * 3600)) else 0;
    const h = whole / 3600;
    const m = whole / 60 % 60;
    const s = whole % 60;

    return (if (h > 0 or length >= 3600)
        std.fmt.bufPrint(buf, "{d}:{d:0>2}:{d:0>2}", .{ h, m, s })
    else
        std.fmt.bufPrint(buf, "{d}:{d:0>2}", .{ m, s })) catch unreachable; // at most "99:00:00"
}

test "a time has an hour only when its file does" {
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("0:00", write(&buf, 0, 245));
    try std.testing.expectEqualStrings("4:05", write(&buf, 245.9, 3599));
    try std.testing.expectEqualStrings("0:04:05", write(&buf, 245.9, 3600));
    try std.testing.expectEqualStrings("1:04:05", write(&buf, 3845, 0));
}

test "a time mpv doesn't know is shown as nothing played" {
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("0:00", write(&buf, -3, 0));
    try std.testing.expectEqualStrings("0:00", write(&buf, std.math.nan(f64), std.math.nan(f64)));
}
