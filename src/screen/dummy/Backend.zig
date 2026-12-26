const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const Blurred = @import("../Blurred.zig");
const Picture = @import("../picture.zig").Picture;
const Stats = @import("../Stats.zig");
const Trouble = @import("../Trouble.zig").Trouble;

const Backend = @This();

trouble: ?Trouble,

pub fn init(b: *Backend, io: std.Io, window: *nanoui.Window, client: mpv.Client) error{}!void {
    _ = .{ io, window, client };
    b.trouble = .system;
}

pub fn deinit(b: *Backend) void {
    _ = b;
}

pub fn adopt(b: *Backend, window: *nanoui.Window) void {
    _ = .{ b, window };
}

/// These draw a title bar to hold it by.
pub fn move(b: *Backend, window: *nanoui.Window) void {
    _ = .{ b, window };
}

pub fn titleBar(b: *const Backend) f32 {
    _ = b;
    return 0;
}

pub fn videoAt(b: *Backend, wanted: nanoui.ui.Rect, moving: bool) nanoui.ui.Rect {
    _ = .{ b, moving };
    return wanted;
}

pub fn showVideo(b: *Backend, at: nanoui.ui.Rect, blurred: ?Blurred) void {
    _ = .{ b, at, blurred };
}

pub fn unseenFor(b: *const Backend) f64 {
    _ = b;
    return 0;
}

pub fn onSeenAgain(b: *Backend, callback: core.Callback) void {
    _ = .{ b, callback };
}

pub fn show(b: *Backend, picture: Picture) void {
    _ = .{ b, picture };
}

pub fn hidePointer(b: *Backend, hidden: bool) void {
    _ = .{ b, hidden };
}

pub fn keepAwake(b: *Backend, on: bool) void {
    _ = .{ b, on };
}

pub fn measure(b: *Backend) void {
    _ = b;
}

pub fn stats(b: *Backend) Stats {
    _ = b;
    return .{};
}
