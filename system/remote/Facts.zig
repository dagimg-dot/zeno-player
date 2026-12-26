const std = @import("std");

/// What the desktop is told of the player.
const Facts = @This();

state: enum { stopped, paused, playing } = .stopped,
/// It plays as soon as more of it is there, and its time stands still.
waits: bool = false,
/// Another number for every file opened.
file: u32 = 0,
title: Text = .{},
artist: Text = .{},
album: Text = .{},
path: Path = .{},
/// Seconds.
time: f64 = 0,
duration: f64 = 0,
speed: f64 = 1,
/// 0 to 1, and 0 when muted.
volume: f64 = 1,
can_play: bool = false,
has_next: bool = false,
has_previous: bool = false,
full_screen: bool = false,
/// The app does nothing it is asked.
locked: bool = false,

/// Where playback gets to in so many seconds from `time`.
pub fn timeAfter(f: *const Facts, time: f64, seconds: f64) f64 {
    if (f.state != .playing or f.waits) return time;
    const now = time + seconds * f.speed;
    return if (f.duration > 0) @min(now, f.duration) else now;
}

/// Whether anything but the time is other than in `before`.
pub fn differs(f: Facts, before: Facts) bool {
    var same_time = f;
    same_time.time = before.time;
    return !std.meta.eql(same_time, before);
}

/// Whether all that is said of the file is the same.
pub fn sameFile(f: *const Facts, other: *const Facts) bool {
    if (f.state == .stopped or other.state == .stopped) return f.state == other.state;
    return f.file == other.file and f.duration == other.duration and std.meta.eql(f.title, other.title) and
        std.meta.eql(f.artist, other.artist) and std.meta.eql(f.album, other.album);
}

pub const Path = struct {
    buf: [longest:0]u8 = @splat(0),

    /// Linux opens none longer.
    pub const longest = 4095;

    pub fn init(path: []const u8) Path {
        var p: Path = .{};
        if (path.len <= longest) @memcpy(p.buf[0..path.len], path);
        return p;
    }

    pub fn slice(p: *const Path) [:0]const u8 {
        return std.mem.sliceTo(&p.buf, 0);
    }
};

/// Text that D-Bus takes: file names may hold any bytes, and it hangs up on
/// what isn't UTF-8.
pub const Text = struct {
    buf: [255:0]u8 = @splat(0),

    pub fn init(name: []const u8) Text {
        var t: Text = .{};
        var w: std.Io.Writer = .fixed(&t.buf);
        // A name too long is cut, perhaps inside its last character.
        w.print("{f}", .{std.unicode.fmtUtf8(name)}) catch {};
        var whole = w.buffered();
        while (!std.unicode.utf8ValidateSlice(whole)) whole = whole[0 .. whole.len - 1];
        @memset(t.buf[whole.len..], 0);
        return t;
    }

    pub fn slice(t: *const Text) [:0]const u8 {
        return std.mem.sliceTo(&t.buf, 0);
    }
};

test "any file name makes text D-Bus takes" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Film", Text.init("Film").slice());
    try expectEqualStrings("a\u{FFFD}b", Text.init("a\xffb").slice());
    const letters: [100][3]u8 = @splat("ፊ".*);
    const long: []const u8 = @ptrCast(&letters);
    const cut: Text = .init(long);
    try std.testing.expect(std.unicode.utf8ValidateSlice(cut.slice()));
    try std.testing.expect(cut.slice().len > 250);
    try std.testing.expect(std.mem.startsWith(u8, long, cut.slice()));
}

test "time goes on by itself only while playing, and not past the end" {
    var f: Facts = .{ .state = .playing, .duration = 20, .speed = 2 };
    try std.testing.expectEqual(16, f.timeAfter(10, 3));
    try std.testing.expectEqual(20, f.timeAfter(10, 30));
    f.state = .paused;
    try std.testing.expectEqual(10, f.timeAfter(10, 3));
}
