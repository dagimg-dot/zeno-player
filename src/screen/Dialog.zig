const core = @import("zeno-core");
const nanoui = @import("nanoui");
const newWindow = @import("new_window.zig").newWindow;
const onMain = @import("main_thread.zig").onMain;

/// A second window that belongs to the player's.
const Dialog = @This();

pub const Options = struct {
    title: []const u8,
    width: f64,
    height: f64,
    min_width: f64,
    min_height: f64,
    view: nanoui.ui.View,
    /// Of its first frame.
    theme: nanoui.ui.Theme,
    /// Called when it closes, whoever closed it.
    closed: core.Callback,
};

window: ?*nanoui.Window = null,
/// Asked to close, and about to.
closing: bool = false,
closed: core.Callback = undefined,

/// The window it made; null when the one about to close stays instead. `d`
/// must stay where it is until it has closed.
pub fn open(d: *Dialog, parent: *nanoui.Window, options: Options) !?*nanoui.Window {
    d.closing = false;
    if (d.window) |window| {
        window.redraw();
        return null;
    }
    const window = try newWindow(parent.app, .{
        .title = options.title,
        .width = options.width,
        .height = options.height,
        .min_width = options.min_width,
        .min_height = options.min_height,
        // Its owner is told of both, and calls `gone` for this one.
        .on_close = parent.on_close,
        .content = .{ .view = options.view },
    }, options.theme);
    d.closed = options.closed;
    d.window = window;
    return window;
}

/// A little later: it is often the window's own frame that asks, which would
/// go on drawing a window that is gone.
pub fn close(d: *Dialog) void {
    if (d.window == null or d.closing) return;
    d.closing = true;
    onMain(d, finishClosing).run();
}

fn finishClosing(d: *Dialog) void {
    if (!d.closing) return;
    if (d.window) |window| window.close();
}

pub fn redraw(d: *Dialog) void {
    if (d.window) |window| window.redraw();
}

/// Its window has closed.
pub fn gone(d: *Dialog) void {
    d.window = null;
    d.closing = false;
    d.closed.run();
}
