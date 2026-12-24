const std = @import("std");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Blurred = @import("../Blurred.zig");
const Globals = @import("Globals.zig");
const Gpu = @import("Gpu.zig");
const Renderer = @import("Renderer.zig");
const Stats = @import("../Stats.zig");
const Visibility = @import("Visibility.zig");
const client = @import("client.zig");
const protocol = @import("protocol.zig");

/// The video's own surface, under the window's: the compositor puts the UI
/// over the picture, so the UI is drawn again only when it changes. For the
/// main thread.
const Layer = @This();

io: std.Io,
globals: *const Globals,
display: *client.Display,
window: *nanoui.Window,
renderer: *Renderer,
surface: u32 = 0,
viewport: u32 = 0,
subsurface: u32 = 0,
/// In points, from the window's corner.
top: i32 = 0,
width: i32 = 0,
height: i32 = 0,
scale120: u32 = 0,
visibility: Visibility = .{},
stats: ?Stats = null,
shown_at: ?f64 = null,

/// `l` must stay where it is from here on.
pub fn init(l: *Layer, io: std.Io, globals: *const Globals, window: *nanoui.Window, renderer: *Renderer) !void {
    const d = globals.display;
    if (globals.subcompositor == 0 or globals.dmabuf == 0 or d.viewporter == 0) return error.CompositorLacksVideoLayers;
    l.* = .{ .io = io, .globals = globals, .display = d, .window = window, .renderer = renderer };

    l.surface = try d.make(null);
    d.request(d.compositor, protocol.wl_compositor.create_surface, &.{.{ .new_id = l.surface }});
    l.subsurface = try d.make(null);
    d.request(globals.subcompositor, protocol.wl_subcompositor.get_subsurface, &.{ .{ .new_id = l.subsurface }, .{ .object = l.surface }, .{ .object = window.wl_surface } });
    d.request(l.subsurface, protocol.wl_subsurface.place_below, &.{.{ .object = window.wl_surface }});
    d.request(l.subsurface, protocol.wl_subsurface.set_desync, &.{});
    l.viewport = try d.make(null);
    d.request(d.viewporter, protocol.wp_viewporter.get_viewport, &.{ .{ .new_id = l.viewport }, .{ .object = l.surface } });

    const nowhere = try d.make(null);
    d.request(d.compositor, protocol.wl_compositor.create_region, &.{.{ .new_id = nowhere }});
    d.request(l.surface, protocol.wl_surface.set_input_region, &.{.{ .object = nowhere }});
    d.request(nowhere, protocol.wl_region.destroy, &.{});
    d.flush();
}

/// `at` starts at the window's left.
pub fn place(l: *Layer, at: nanoui.ui.Rect) void {
    const top: i32 = @intFromFloat(at.y);
    if (top != l.top) {
        l.top = top;
        // Takes effect with the window's next frame, which is being drawn.
        l.display.request(l.subsurface, protocol.wl_subsurface.set_position, &.{ .{ .int = 0 }, .{ .int = top } });
    }

    const w: i32 = @intFromFloat(at.w);
    const h: i32 = @intFromFloat(at.h);
    const scale = l.window.scale120;
    if (w <= 0 or h <= 0 or (w == l.width and h == l.height and scale == l.scale120)) return;
    l.width = w;
    l.height = h;
    l.scale120 = scale;
    l.renderer.resize(pixels(w, scale), pixels(h, scale));
}

fn pixels(points: i32, scale120: u32) u32 {
    return @intCast(@divTrunc(@as(i64, points) * scale120 + 60, 120));
}

pub fn blur(l: *Layer, blurred: ?Blurred) void {
    const b = blurred orelse return l.renderer.blur(null);
    const scale = @as(f32, @floatFromInt(l.window.scale120)) / 120;
    l.renderer.blur(.{
        .x = b.at.x * scale,
        .y = (b.at.y - @as(f32, @floatFromInt(l.top))) * scale,
        .w = b.at.w * scale,
        .h = b.at.h * scale,
        .radius = b.radius * scale,
        .strength = b.strength,
        .light = b.light,
    });
}

pub fn measure(l: *Layer) void {
    l.stats = .{};
    l.shown_at = null;
}

pub fn present(l: *Layer) void {
    const d = l.display;
    while (l.renderer.takeRetired()) |id| d.request(id, protocol.wl_buffer.destroy, &.{});

    while (l.renderer.takeReady()) |slot| {
        const b = &slot.buffer;
        if (slot.wl_buffer == 0) slot.wl_buffer = l.import(b) catch |e| {
            std.log.err("video: the picture can't be shown: {t}", .{e});
            return;
        };
        d.request(l.surface, protocol.wl_surface.attach, &.{ .{ .object = slot.wl_buffer }, .{ .int = 0 }, .{ .int = 0 } });
        d.request(l.surface, protocol.wl_surface.damage_buffer, &.{ .{ .int = 0 }, .{ .int = 0 }, .{ .int = @intCast(b.width) }, .{ .int = @intCast(b.height) } });
        d.request(l.viewport, protocol.wp_viewport.set_destination, &.{ .{ .int = l.width }, .{ .int = l.height } });
        if (l.stats != null) l.askWhenPresented();
        if (l.visibility.gave(system.clock.now(l.io))) l.askForNext();
        l.renderer.setSeen(l.visibility.seen);
        d.request(l.surface, protocol.wl_surface.commit, &.{});
    }
    d.flush();
}

fn askWhenPresented(l: *Layer) void {
    if (l.globals.presentation == 0) return;
    const id = l.display.make(client.handler(Layer, l, onPresented)) catch return;
    l.display.request(l.globals.presentation, protocol.wp_presentation.feedback, &.{ .{ .object = l.surface }, .{ .new_id = id } });
}

fn askForNext(l: *Layer) void {
    const id = l.display.make(client.handler(Layer, l, onNextWanted)) catch return;
    l.display.request(l.surface, protocol.wl_surface.frame, &.{.{ .new_id = id }});
}

fn import(l: *Layer, b: *Gpu.Buffer) !u32 {
    const d = l.display;
    const params = try d.make(null);
    d.request(l.globals.dmabuf, protocol.zwp_linux_dmabuf.create_params, &.{.{ .new_id = params }});
    for (b.planes[0..b.plane_count], 0..) |p, i| d.request(params, protocol.zwp_linux_buffer_params.add, &.{
        .{ .fd = p.fd },       .{ .uint = @intCast(i) },                 .{ .uint = p.offset },
        .{ .uint = p.stride }, .{ .uint = @truncate(b.modifier >> 32) }, .{ .uint = @truncate(b.modifier) },
    });

    const id = try d.make(client.handler(Layer, l, onRelease));
    const no_flags = 0;
    d.request(params, protocol.zwp_linux_buffer_params.create_immed, &.{ .{ .new_id = id }, .{ .int = @intCast(b.width) }, .{ .int = @intCast(b.height) }, .{ .uint = Gpu.format }, .{ .uint = no_flags } });
    d.request(params, protocol.zwp_linux_buffer_params.destroy, &.{});
    b.closePlanes();
    return id;
}

fn onRelease(l: *Layer, e: client.Event) void {
    if (e.opcode == protocol.wl_buffer.event.release) l.renderer.release(e.object);
}

fn onNextWanted(l: *Layer, _: client.Event) void {
    l.visibility.asked(system.clock.now(l.io));
    // Out of sight still gets a picture now and then: how soon it is asked
    // after tells when the window is back.
    if (l.visibility.seen) l.renderer.setSeen(true) else l.renderer.drawAgain();
}

fn onPresented(l: *Layer, e: client.Event) void {
    const event = protocol.wp_presentation_feedback.event;
    const s = if (l.stats) |*s| s else return;
    switch (e.opcode) {
        event.presented => {
            var r = e.reader();
            const seconds: u64 = @as(u64, r.uint()) << 32 | r.uint();
            const at = @as(f64, @floatFromInt(seconds)) + @as(f64, @floatFromInt(r.uint())) / std.time.ns_per_s;
            const refresh_and_sequence = 3;
            for (0..refresh_and_sequence) |_| _ = r.uint();

            s.shown += 1;
            if (r.uint() & protocol.wp_presentation_feedback.zero_copy != 0) s.zero_copy += 1;
            if (l.shown_at) |before| s.longest_gap = @max(s.longest_gap, at - before);
            l.shown_at = at;
        },
        event.discarded => s.discarded += 1,
        else => {},
    }
}
