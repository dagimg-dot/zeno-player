const std = @import("std");
const builtin = @import("builtin");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const Blurred = @import("Blurred.zig");
const Stats = @import("Stats.zig");
const Trouble = @import("Trouble.zig").Trouble;

const Backend = switch (builtin.os.tag) {
    .linux => @import("linux/Backend.zig"),
    else => @import("dummy/Backend.zig"),
};

/// The window and the video under it. Until `attach` there is neither, and
/// everything asked of it does nothing: so it is in tests.
const Screen = @This();

window: ?*nanoui.Window = null,
backend: Backend = undefined,
/// Set by `attach` when it finds that video can't be shown here.
trouble: ?Trouble = null,

/// `s` must stay where it is until `detach`.
pub fn attach(s: *Screen, gpa: std.mem.Allocator, io: std.Io, window: *nanoui.Window, client: mpv.Client) !void {
    try s.backend.init(gpa, io, window, client);
    s.window = window;
    s.trouble = s.backend.trouble;
}

/// To be called before the client is gone.
pub fn detach(s: *Screen) void {
    if (s.window == null) return;
    s.window = null;
    s.backend.deinit();
}

pub fn redraw(s: *Screen) void {
    if (s.window) |window| window.redraw();
}

pub fn setTitle(s: *Screen, title: []const u8) void {
    if (s.window) |window| window.setTitle(title);
}

pub fn isFullScreen(s: *const Screen) bool {
    return if (s.window) |window| window.isFullScreen() else false;
}

pub fn setFullScreen(s: *Screen, full: bool) void {
    if (s.window) |window| window.setFullScreen(full);
}

/// For when no frame may come to close it in: none does out of sight.
pub fn close(s: *Screen) void {
    if (s.window) |window| window.close();
}

pub fn placeVideo(s: *Screen, width: f32) void {
    if (s.window != null) s.backend.placeVideo(width);
}

pub fn blur(s: *Screen, blurred: ?Blurred) void {
    if (s.window != null) s.backend.blur(blurred);
}

pub fn hidePointer(s: *Screen, hidden: bool) void {
    if (s.window != null) s.backend.hidePointer(hidden);
}

pub fn keepAwake(s: *Screen, on: bool) void {
    if (s.window != null) s.backend.keepAwake(on);
}

pub fn measure(s: *Screen) void {
    if (s.window != null) s.backend.measure();
}

pub fn stats(s: *Screen) Stats {
    return if (s.window != null) s.backend.stats() else .{};
}

test "a screen without a window takes everything and does nothing" {
    var s: Screen = .{};
    s.redraw();
    s.setTitle("Film");
    s.setFullScreen(true);
    s.placeVideo(100);
    s.blur(null);
    s.hidePointer(true);
    s.keepAwake(true);
    s.measure();
    s.detach();
    try std.testing.expect(!s.isFullScreen());
    try std.testing.expectEqual(0, s.stats().drawn);
}
