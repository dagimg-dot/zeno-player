const std = @import("std");
const builtin = @import("builtin");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const Blurred = @import("Blurred.zig");
const Dialog = @import("Dialog.zig");
const Picture = @import("picture.zig").Picture;
const Stats = @import("Stats.zig");
const Trouble = @import("Trouble.zig").Trouble;
const onMain = @import("main_thread.zig").onMain;

const Backend = switch (builtin.os.tag) {
    .linux => @import("linux/Backend.zig"),
    else => @import("dummy/Backend.zig"),
};

/// The window and the video under it. Until `attach` there is neither, and
/// what is asked of it is only noted: so it is in tests.
const Screen = @This();

window: ?*nanoui.Window = null,
backend: Backend = undefined,
/// Above this one, and gone with it.
dialog: Dialog = .{},
/// Set by `attach` when it finds that video can't be shown here.
trouble: ?Trouble = null,
without_window: struct {
    title_bar: f32 = 0,
    full: bool = false,
    closed: bool = false,
    copied: []const u8 = "",
    unseen_for: f64 = 0,
    picture: Picture = .current,
} = .{},

/// `s` must stay where it is until `detach`.
pub fn attach(s: *Screen, io: std.Io, window: *nanoui.Window, client: mpv.Client) !void {
    try s.backend.init(io, window, client);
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

fn onClose(ctx: *anyopaque, window: *nanoui.Window) void {
    const s: *Screen = @ptrCast(@alignCast(ctx));
    if (window == s.dialog.window) s.dialog.gone() else s.dialog.close();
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

/// The text copied last, in any app, or null.
pub fn copied(s: *const Screen, gpa: std.mem.Allocator) ?[]u8 {
    if (s.window == null) return gpa.dupe(u8, s.without_window.copied) catch null;
    return nanoui.clipboard.readText(gpa) catch null;
}

/// Calls back once, on the main thread, whether or not the window is in sight
/// by then.
pub fn after(s: *Screen, milliseconds: u32, callback: core.Callback) void {
    if (s.window != null) nanoui.App.after(milliseconds, callback.ctx, callback.call);
}

pub fn isFullScreen(s: *const Screen) bool {
    return if (s.window) |window| window.isFullScreen() else s.without_window.full;
}

pub fn setFullScreen(s: *Screen, full: bool) void {
    if (s.window) |window| window.setFullScreen(full) else s.without_window.full = full;
}

/// A little later: a frame may be asking, and would go on drawing a window
/// that is gone. Not in the next frame: none comes out of sight.
pub fn close(s: *Screen) void {
    if (s.window == null) s.without_window.closed = true else onMain(s, closeNow).run();
}

fn closeNow(s: *Screen) void {
    if (s.window) |window| window.close();
}

/// How much of the window's height its title bar takes, where the desktop
/// leaves it to nanoui to draw one inside the window.
pub fn titleBar(s: *const Screen) f32 {
    return if (s.window != null) s.backend.titleBar() else s.without_window.title_bar;
}

/// Where the video is in the frame being drawn, in points from the window's
/// corner. That is where it is `wanted`, unless it is `moving` or has yet to
/// get there: then it is where the last finished picture has it, and what the
/// frame puts beside it reaches the screen together with that picture.
pub fn videoAt(s: *Screen, wanted: nanoui.ui.Rect, moving: bool) nanoui.ui.Rect {
    return if (s.window != null) s.backend.videoAt(wanted, moving) else wanted;
}

/// What the pictures to come are like. Asked in every frame.
pub fn showVideo(s: *Screen, at: nanoui.ui.Rect, blurred: ?Blurred) void {
    if (s.window != null) s.backend.showVideo(at, blurred);
}

/// Seconds nobody has seen the video, as when the window is on another
/// workspace. It takes a moment to notice.
pub fn unseenFor(s: *const Screen) f64 {
    return if (s.window != null) s.backend.unseenFor() else s.without_window.unseen_for;
}

/// `callback` is run on the main thread when that is over.
pub fn onSeenAgain(s: *Screen, callback: core.Callback) void {
    if (s.window != null) s.backend.onSeenAgain(callback);
}

/// mpv has nothing but black to show once it is told to make no pictures, so
/// the screen is told first.
pub fn show(s: *Screen, picture: Picture) void {
    if (s.window != null) s.backend.show(picture) else s.without_window.picture = picture;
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

test "a screen without a window takes everything" {
    var s: Screen = .{};
    s.redrawAll();
    s.closeDialog();
    s.setTitle("Film");
    s.setFullScreen(true);
    const wanted: nanoui.ui.Rect = .{ .w = 100, .h = 100 };
    try std.testing.expectEqual(wanted, s.videoAt(wanted, true));
    s.showVideo(wanted, null);
    s.hidePointer(true);
    s.keepAwake(true);
    s.show(.last);
    s.measure();
    s.detach();
    try std.testing.expectEqual(0, s.stats().drawn);
}
