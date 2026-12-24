const std = @import("std");

/// What the desktop is told of the player.
const Facts = @This();

state: enum { stopped, paused, playing } = .stopped,
/// Another number for every file opened.
file: u32 = 0,
title: Title = .{},
/// Seconds.
time: f64 = 0,
duration: f64 = 0,
speed: f64 = 1,
/// 0 to 1.
volume: f64 = 1,
can_play: bool = false,
has_next: bool = false,
has_previous: bool = false,

/// Where playback is `seconds` after it was at `time`.
pub fn timeAfter(f: *const Facts, seconds: f64) f64 {
    if (f.state != .playing) return f.time;
    const now = f.time + seconds * f.speed;
    return if (f.duration > 0) @min(now, f.duration) else now;
}

/// Whether anything but the time is other than in `before`.
pub fn differs(f: Facts, before: Facts) bool {
    var same_time = f;
    same_time.time = before.time;
    return !std.meta.eql(same_time, before);
}

/// Text that D-Bus takes: file names may hold any bytes, and it hangs up on
/// what isn't UTF-8.
pub const Title = struct {
    buf: [255:0]u8 = @splat(0),

    pub fn init(name: []const u8) Title {
        var t: Title = .{};
        var w: std.Io.Writer = .fixed(&t.buf);
        // A name too long is cut, perhaps inside its last character.
        w.print("{f}", .{std.unicode.fmtUtf8(name)}) catch {};
        var whole = w.buffered();
        while (!std.unicode.utf8ValidateSlice(whole)) whole = whole[0 .. whole.len - 1];
        @memset(t.buf[whole.len..], 0);
        return t;
    }

    pub fn slice(t: *const Title) [:0]const u8 {
        return std.mem.sliceTo(&t.buf, 0);
    }
};

test "any file name makes a title D-Bus takes" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Film", Title.init("Film").slice());
    try expectEqualStrings("a\u{FFFD}b", Title.init("a\xffb").slice());
    const letters: [100][3]u8 = @splat("ፊ".*);
    const long: []const u8 = @ptrCast(&letters);
    const cut: Title = .init(long);
    try std.testing.expect(std.unicode.utf8ValidateSlice(cut.slice()));
    try std.testing.expect(cut.slice().len > 250);
    try std.testing.expect(std.mem.startsWith(u8, long, cut.slice()));
}

test "time goes on by itself only while playing, and not past the end" {
    var f: Facts = .{ .state = .playing, .time = 10, .duration = 20, .speed = 2 };
    try std.testing.expectEqual(16, f.timeAfter(3));
    try std.testing.expectEqual(20, f.timeAfter(30));
    f.state = .paused;
    try std.testing.expectEqual(10, f.timeAfter(3));
}
