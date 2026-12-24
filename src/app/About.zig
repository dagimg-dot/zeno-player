const std = @import("std");
const builtin = @import("builtin");
const core = @import("zeno-core");
const Notices = @import("Notices.zig");
const Player = @import("zeno-player").Player;

/// What Zeno says of itself, and where its pages are.
const About = @This();

const home = "https://github.com/dagimg-dot/zeno-player";

pub const built_with = "Zig " ++ builtin.zig_version_string ++ " - " ++ (if (builtin.mode == .debug) "Debug" else "Release");

pub const Link = enum { github, documentation, report };

notices: *Notices,
mpv: core.Text(64),
/// This and the next are told by whoever starts the app.
version: []const u8 = "",
/// "" when git couldn't tell while it was built.
commit: []const u8 = "",
/// Opens an address in the browser. Null in tests, which never should.
browse: ?*const fn (address: []const u8) bool = null,

pub fn init(notices: *Notices, player: *const Player) About {
    var buf: [64]u8 = undefined;
    return .{ .notices = notices, .mpv = .init(player.mpvVersion(&buf)) };
}

pub fn open(a: *const About, link: Link) void {
    const browse = a.browse orelse return;
    var buf: [1024]u8 = undefined;
    const it = a.address(link, &buf);
    if (!browse(it)) a.notices.warn("Couldn't open the browser", it);
}

fn address(a: *const About, link: Link, buf: []u8) []const u8 {
    return switch (link) {
        .github => home,
        .documentation => home ++ "#readme",
        .report => a.reportAddress(buf) catch home ++ "/issues/new",
    };
}

/// A new issue that already says what is asked first.
fn reportAddress(a: *const About, buf: []u8) ![]const u8 {
    var words: [320]u8 = undefined;
    const body = try std.fmt.bufPrint(&words, "\n\nZeno {s} ({s}), {s}, {s}", .{ a.version, if (a.commit.len > 0) a.commit else "no commit", built_with, a.mpv.slice() });
    var w: std.Io.Writer = .fixed(buf);
    try w.writeAll(home ++ "/issues/new?body=");
    try core.uri.writeEncoded(&w, body);
    return w.buffered();
}
