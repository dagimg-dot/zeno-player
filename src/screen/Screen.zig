const std = @import("std");
const builtin = @import("builtin");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const Blurred = @import("Blurred.zig");
const Dialog = @import("Dialog.zig");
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
/// Above this one, and gone with it.
dialog: Dialog = .{},
/// Set by `attach` when it finds that video can't be shown here.
trouble: ?Trouble = null,
/// What `titleBar` says without a window, for tests.
title_bar: f32 = 0,

/// `s` must stay where it is until `detach`.
pub fn attach(s: *Screen, gpa: std.mem.Allocator, io: std.Io, window: *nanoui.Window, client: mpv.Client) !void {
    try s.backend.init(gpa, io, window, client);
    s.window = window;
    window.on_close = .{ .ctx = s, .func = onClose };
    s.trouble = s.backend.trouble;
}

/// To be called before the client is gone.
pub fn detach(s: *Screen) void {
    if (s.window == null) return;
    s.window = null;
    s.backend.deinit();
}

fn onClose(ctx: *anyopaque, _: *nanoui.Window) void {
    const s: *Screen = @ptrCast(@alignCast(ctx));
    s.dialog.close();
}

pub fn redraw(s: *Screen) void {
    if (s.window) |window| window.redraw();
}

/// For what the second window shows too.
pub fn redrawAll(s: *Screen) void {
    s.redraw();
    s.dialog.redraw();
}

pub fn openDialog(s: *Screen, options: Dialog.Options) !void {
    const window = s.window orelse return;
    if (try s.dialog.open(window, options)) |made| s.backend.adopt(made);
}

pub fn closeDialog(s: *Screen) void {
    s.dialog.close();
}

/// The second window goes with the pointer for as long as the button now down
/// is held. The desktop does it, and keeps the release to itself.
pub fn moveDialog(s: *Screen) void {
    if (s.dialog.window) |window| s.backend.move(window);
}

pub fn setTitle(s: *Screen, title: []const u8) void {
    if (s.window) |window| window.setTitle(title);
}

/// Calls back once, on the main thread, whether or not the window is in sight
/// by then.
pub fn after(s: *Screen, milliseconds: u32, callback: core.Callback) void {
    if (s.window != null) nanoui.App.after(milliseconds, callback.ctx, callback.call);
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

/// How much of the window's height its title bar takes, where the desktop
/// leaves it to nanoui to draw one inside the window.
pub fn titleBar(s: *const Screen) f32 {
    return if (s.window != null) s.backend.titleBar() else s.title_bar;
}

/// In points from the window's corner.
pub fn placeVideo(s: *Screen, at: nanoui.ui.Rect) void {
    if (s.window != null) s.backend.placeVideo(at);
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
    s.redrawAll();
    s.closeDialog();
    s.setTitle("Film");
    s.setFullScreen(true);
    s.placeVideo(.{ .w = 100, .h = 100 });
    s.blur(null);
    s.hidePointer(true);
    s.keepAwake(true);
    s.measure();
    s.detach();
    try std.testing.expect(!s.isFullScreen());
    try std.testing.expectEqual(0, s.stats().drawn);
}
