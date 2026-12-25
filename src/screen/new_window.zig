const std = @import("std");
const builtin = @import("builtin");
const nanoui = @import("nanoui");

const first_theme = switch (builtin.os.tag) {
    .linux => @import("linux/first_theme.zig"),
    else => @import("dummy/first_theme.zig"),
};

/// A window whose first frame is drawn in `theme`; from then on its view
/// chooses. As one of the `options` a theme would stay for good, its font too.
/// With none, nanoui asks the desktop for the first, which may take a quarter
/// of a second to answer.
pub fn newWindow(app: *nanoui.App, options: nanoui.WindowOptions, theme: nanoui.ui.Theme) !*nanoui.Window {
    std.debug.assert(options.theme == null);
    const window = try app.newWindow(options);
    first_theme.set(window, theme);
    return window;
}
