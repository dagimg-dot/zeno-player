const std = @import("std");
const nanoui = @import("nanoui");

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

    // Without a display: nothing is shown, and the desktop can't be asked.
    var app: nanoui.App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .options = .{}, .flags = .{ .hidden = true }, .headless = true };
    defer app.windows.deinit(app.gpa);
    const window = try app.newWindow(.{ .title = "", .width = 100, .height = 100, .content = .{ .view = .init(&view, View.draw) } });
    defer app.gpa.destroy(window);
    const surface = try std.meta.Child(std.meta.Child(@FieldType(nanoui.Window, "surface"))).create(window, window.view.?, window.theme);
    defer surface.destroy();
    window.surface = surface;

    set(window, black);
    surface.resized(.{ .w = 100, .h = 100 }, 1);
    surface.frame();
    try std.testing.expectEqualStrings("One", view.began.?.font.?);
    try std.testing.expectEqual(1, view.built);

    view.chosen = white;
    surface.frame();
    surface.frame();
    try std.testing.expectEqualStrings("Another", view.began.?.font.?);
}
