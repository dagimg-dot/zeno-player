const std = @import("std");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const Blurred = @import("../Blurred.zig");
const Stats = @import("../Stats.zig");
const Trouble = @import("../Trouble.zig").Trouble;

const Backend = @This();

trouble: ?Trouble,

pub fn init(b: *Backend, gpa: std.mem.Allocator, io: std.Io, window: *nanoui.Window, client: mpv.Client) error{}!void {
    _ = .{ gpa, io, window, client };
    b.trouble = .system;
}

pub fn deinit(b: *Backend) void {
    _ = b;
}

pub fn adopt(b: *Backend, window: *nanoui.Window) void {
    _ = .{ b, window };
}

pub fn closing(b: *Backend, window: *nanoui.Window) void {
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

pub fn placeVideo(b: *Backend, at: nanoui.ui.Rect) void {
    _ = .{ b, at };
}

pub fn blur(b: *Backend, blurred: ?Blurred) void {
    _ = .{ b, blurred };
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
