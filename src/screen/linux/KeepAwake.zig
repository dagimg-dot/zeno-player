const nanoui = @import("nanoui");
const Globals = @import("Globals.zig");
const protocol = @import("protocol.zig");

const KeepAwake = @This();

globals: *Globals,
window: *nanoui.Window,
/// 0 while there is none.
inhibitor: u32 = 0,

pub fn set(k: *KeepAwake, on: bool) void {
    const g = k.globals;
    if (on == (k.inhibitor != 0) or g.idle_inhibit == 0) return;

    if (on) {
        k.inhibitor = g.display.make(null) catch return;
        g.display.request(g.idle_inhibit, protocol.zwp_idle_inhibit_manager.create_inhibitor, &.{ .{ .new_id = k.inhibitor }, .{ .object = k.window.wl_surface } });
    } else {
        g.display.request(k.inhibitor, protocol.zwp_idle_inhibitor.destroy, &.{});
        k.inhibitor = 0;
    }
    g.display.flush();
}
