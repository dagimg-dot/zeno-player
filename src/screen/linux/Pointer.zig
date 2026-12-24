const nanoui = @import("nanoui");
const protocol = @import("protocol.zig");

const Pointer = @This();

window: *nanoui.Window,
hidden: bool = false,

pub fn hide(p: *Pointer, hidden: bool) void {
    if (p.hidden == hidden) return;
    const d = p.window.app.display_conn orelse return;
    const surface = p.window.surface orelse return;
    if (d.pointer == 0) return;

    p.hidden = hidden;
    // nanoui sets the shape only when it changes: 0 makes it set it again.
    surface.shape = 0;
    if (hidden) {
        const no_surface = 0;
        d.request(d.pointer, protocol.wl_pointer.set_cursor, &.{ .{ .uint = d.pointer_serial }, .{ .object = no_surface }, .{ .int = 0 }, .{ .int = 0 } });
    } else surface.updateCursor();
    d.flush();
}
