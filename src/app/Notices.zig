const std = @import("std");
const nanoui = @import("nanoui");
const Message = @import("Message.zig");
const Screen = @import("zeno-screen").Screen;

const Notices = @This();

screen: *Screen,
message: Message = .{},
toaster: nanoui.kit.Toaster,

pub fn init(gpa: std.mem.Allocator, screen: *Screen) Notices {
    return .{ .screen = screen, .toaster = .{ .gpa = gpa, .corner = .top_right } };
}

pub fn deinit(n: *Notices) void {
    n.toaster.deinit();
}

pub fn say(n: *Notices, comptime fmt: []const u8, args: anytype) void {
    n.message.set(fmt, args);
    n.screen.redrawAll();
}

pub fn warn(n: *Notices, title: []const u8, detail: []const u8) void {
    n.toaster.push(.{ .status = .warning, .title = title, .message = detail, .duration = 5 });
    n.screen.redraw();
}
