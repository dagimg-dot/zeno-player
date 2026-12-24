const std = @import("std");
const nanoui = @import("nanoui");
const client = @import("client.zig");
const Gpu = @import("Gpu.zig");
const protocol = @import("protocol.zig");

/// What the compositor has that nanoui doesn't bind. Each is 0 when it lacks it.
const Globals = @This();

display: *client.Display,
registry: u32 = 0,
subcompositor: u32 = 0,
dmabuf: u32 = 0,
presentation: u32 = 0,
idle_inhibit: u32 = 0,
/// The buffer layouts the compositor takes for the video's format.
modifiers: [64]u64 = undefined,
modifier_count: usize = 0,
/// The graphics card the compositor runs on, if it says.
main_device: ?u64 = null,

pub fn init(g: *Globals, app: *nanoui.App) !void {
    const d = app.display_conn orelse return error.NoWayland;
    g.* = .{ .display = d };
    g.registry = try d.make(client.handler(Globals, g, onRegistry));
    d.request(protocol.wl_display.id, protocol.wl_display.get_registry, &.{.{ .new_id = g.registry }});
    // One for the names, one for what those bound say of themselves.
    try d.roundtrip();
    try d.roundtrip();
}

pub fn offeredModifiers(g: *const Globals) []const u64 {
    return g.modifiers[0..g.modifier_count];
}

fn onRegistry(g: *Globals, e: client.Event) void {
    if (e.opcode != protocol.wl_registry.event.global) return;
    var r = e.reader();
    const name = r.uint();
    const interface = r.string() orelse return;
    const version = r.uint();
    if (std.mem.eql(u8, interface, "wl_subcompositor")) {
        g.subcompositor = g.bind(name, interface, 1, null);
    } else if (std.mem.eql(u8, interface, "zwp_linux_dmabuf_v1") and version >= 3) {
        g.dmabuf = g.bind(name, interface, 3, client.handler(Globals, g, onDmabuf));
        if (version >= 4) g.askMainDevice(name, interface);
    } else if (std.mem.eql(u8, interface, "wp_presentation")) {
        g.presentation = g.bind(name, interface, 1, null);
    } else if (std.mem.eql(u8, interface, "zwp_idle_inhibit_manager_v1")) {
        g.idle_inhibit = g.bind(name, interface, 1, null);
    }
}

fn bind(g: *Globals, name: u32, interface: []const u8, version: u32, h: ?client.Handler) u32 {
    const id = g.display.make(h) catch return 0;
    g.display.request(g.registry, protocol.wl_registry.bind, &.{ .{ .uint = name }, .{ .string = interface }, .{ .uint = version }, .{ .new_id = id } });
    return id;
}

/// Through a second binding: from version 4 on, the first would no longer be
/// told of the modifiers one by one.
fn askMainDevice(g: *Globals, name: u32, interface: []const u8) void {
    const dmabuf = g.bind(name, interface, 4, null);
    const feedback = g.display.make(client.handler(Globals, g, onFeedback)) catch return;
    if (dmabuf != 0) g.display.request(dmabuf, protocol.zwp_linux_dmabuf.get_default_feedback, &.{.{ .new_id = feedback }});
}

fn onFeedback(g: *Globals, e: client.Event) void {
    const event = protocol.zwp_linux_dmabuf_feedback.event;
    switch (e.opcode) {
        // Unused, but it comes with a file, which is this one's to close.
        event.format_table => if (g.display.conn.takeFd()) |fd| {
            _ = std.os.linux.close(fd);
        },
        event.main_device => {
            var r = e.reader();
            const device = r.array();
            if (device.len == @sizeOf(u64)) g.main_device = std.mem.readInt(u64, device[0..@sizeOf(u64)], .native);
        },
        event.done => g.display.request(e.object, protocol.zwp_linux_dmabuf_feedback.destroy, &.{}),
        else => {},
    }
}

fn onDmabuf(g: *Globals, e: client.Event) void {
    if (e.opcode != protocol.zwp_linux_dmabuf.event.modifier) return;
    var r = e.reader();
    if (r.uint() != Gpu.format or g.modifier_count == g.modifiers.len) return;
    const high: u64 = r.uint();
    g.modifiers[g.modifier_count] = high << 32 | r.uint();
    g.modifier_count += 1;
}
