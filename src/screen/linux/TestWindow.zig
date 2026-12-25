const std = @import("std");
const nanoui = @import("nanoui");
const client = @import("client.zig");

/// A window for tests, without a display: its frames are built and shown
/// nowhere.
const TestWindow = @This();

app: nanoui.App,
window: *nanoui.Window,
surface: *client.Surface,

/// `t` must stay where it is until `deinit`.
pub fn init(t: *TestWindow, view: nanoui.ui.View, size: nanoui.ui.Size) !void {
    t.app = .{ .gpa = std.testing.allocator, .io = std.testing.io, .options = .{}, .flags = .{ .hidden = true }, .headless = true };
    errdefer t.app.windows.deinit(t.app.gpa);
    t.window = try t.app.newWindow(.{ .title = "", .width = size.w, .height = size.h, .content = .{ .view = view } });
    errdefer t.app.gpa.destroy(t.window);
    t.surface = try client.Surface.create(t.window, t.window.view.?, t.window.theme);
    t.window.surface = t.surface;
}

pub fn deinit(t: *TestWindow) void {
    t.surface.destroy();
    t.app.gpa.destroy(t.window);
    t.app.windows.deinit(t.app.gpa);
}
