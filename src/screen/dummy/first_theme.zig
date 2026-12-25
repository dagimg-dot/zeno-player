const nanoui = @import("nanoui");

/// These know whether they are dark without asking.
pub fn set(window: *nanoui.Window, theme: nanoui.ui.Theme) void {
    _ = .{ window, theme };
}
