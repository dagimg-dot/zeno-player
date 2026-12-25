const std = @import("std");
const nanoui = @import("nanoui");
const TestWindow = @import("TestWindow.zig");

const ui = nanoui.ui;

/// Before the first frame of `window`: as if its view had chosen it.
pub fn set(window: *nanoui.Window, theme: ui.Theme) void {
    if (window.surface) |surface| surface.theme_chosen = theme;
}

test "a window starts in the theme it is given, and follows its view from there" {
    const View = struct {
        chosen: ui.Theme,
        /// What each frame began with, and how many times one was built.
        began: ?ui.Theme = null,
        built: usize = 0,

        fn draw(v: *@This(), c: *ui.Context) void {
            v.began = c.theme;
            v.built += 1;
            c.theme = v.chosen;
            c.theme_chosen = v.chosen;
        }
    };
    var black: ui.Theme = .dark_theme;
    black.font = "One";
    var white: ui.Theme = .light;
    white.font = "Another";
    var view: View = .{ .chosen = black };

    var t: TestWindow = undefined;
    try t.init(.init(&view, View.draw), .{ .w = 100, .h = 100 });
    defer t.deinit();

    set(t.window, black);
    t.surface.resized(.{ .w = 100, .h = 100 }, 1);
    t.surface.frame();
    try std.testing.expectEqualStrings("One", view.began.?.font.?);
    try std.testing.expectEqual(1, view.built);

    view.chosen = white;
    t.surface.frame();
    t.surface.frame();
    try std.testing.expectEqualStrings("Another", view.began.?.font.?);
}
