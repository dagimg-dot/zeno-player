const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Blur = @import("Blur.zig");
const Blurred = @import("../Blurred.zig");
const Globals = @import("Globals.zig");
const Gpu = @import("Gpu.zig");
const Picture = @import("../picture.zig").Picture;
const Renderer = @import("Renderer.zig");
const Stats = @import("../Stats.zig");
const Visibility = @import("Visibility.zig");
const client = @import("client.zig");
const protocol = @import("protocol.zig");
const onMain = @import("../main_thread.zig").onMain;

/// The video's own surface, under the window's: the compositor puts the UI
/// over the picture, so the UI is drawn again only when it changes. For the
/// main thread.
const Layer = @This();

/// Seconds without a picture until the window goes on alone.
const patience = 0.25;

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
/// What was last asked for, and what the last picture shown is like, in points.
asked: [2]i32 = .{ 0, 0 },
shown: [2]i32 = .{ 0, 0 },
/// The window's width when that was asked for.
across: f64 = 0,
travel: enum {
    still,
    /// The compositor keeps each picture for the window's next frame, and
    /// shows them as one.
    together,
    /// Pictures don't come, and the window doesn't wait for them.
    apart,
} = .still,
/// The picture has got to where it is wanted.
arrived: bool = false,
last_came: f64 = 0,
visibility: Visibility = .{},
/// Run when the video is seen again.
seen_again: ?core.Callback = null,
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

/// See `Screen.videoAt`.
pub fn videoAt(l: *Layer, wanted: nanoui.ui.Rect, moving: bool) nanoui.ui.Rect {
    const goal = sizeOf(wanted);
    // Then there is no telling where in the window an earlier picture goes.
    const resized = l.shown[1] != goal[1] or l.across != l.window.width;
    switch (l.travel) {
        .still => if (!resized and (moving or l.shown[0] != goal[0])) l.leave(),
        .together => if (resized) l.part(.still),
        .apart => if (!moving) {
            l.travel = .still;
        },
    }
    if (l.travel != .together) return wanted;

    const now = system.clock.now(l.io);
    const slot = l.renderer.takeNewest();
    if (slot) |new| {
        l.last_came = now;
        if (l.give(new, new.look.points)) l.shown = new.look.points;
    }
    if (now - l.last_came > patience) {
        l.part(.apart);
        return wanted;
    }
    l.arrived = !moving and l.shown[0] == goal[0];
    if (slot != null or l.arrived) onMain(l, afterFrame).run();
    return .{ .x = wanted.x, .y = wanted.y, .w = @floatFromInt(l.shown[0]), .h = wanted.h };
}

fn leave(l: *Layer) void {
    l.travel = .together;
    l.last_came = system.clock.now(l.io);
    l.renderer.hurry(true);
    l.display.request(l.subsurface, protocol.wl_subsurface.set_sync, &.{});
    l.lookAgain();
}

/// Has a frame drawn should pictures stop: else nothing would notice.
fn lookAgain(l: *Layer) void {
    if (l.travel != .together) return;
    if (system.clock.now(l.io) - l.last_came > patience) l.window.redraw();
    nanoui.App.after(patience * std.time.ms_per_s, l, struct {
        fn call(ctx: ?*anyopaque) callconv(.c) void {
            lookAgain(@ptrCast(@alignCast(ctx.?)));
        }
    }.call);
}

fn afterFrame(l: *Layer) void {
    if (l.travel != .together) return;
    // The window's frame takes the picture along. Without a change in the
    // window there was none, and nanoui waits for no answer to it.
    if (l.window.callback == 0) l.display.request(l.window.wl_surface, protocol.wl_surface.commit, &.{});
    if (l.arrived) l.part(.still);
    l.display.flush();
}

fn part(l: *Layer, how: @FieldType(Layer, "travel")) void {
    l.travel = how;
    l.renderer.hurry(false);
    l.display.request(l.subsurface, protocol.wl_subsurface.set_desync, &.{});
    l.present();
}

/// See `Screen.showVideo`. `place` starts at the window's left.
pub fn showVideo(l: *Layer, place: nanoui.ui.Rect, blurred: ?Blurred) void {
    const top: i32 = @intFromFloat(place.y);
    if (top != l.top) {
        l.top = top;
        // Takes effect with the window's next frame, which is being drawn.
        l.display.request(l.subsurface, protocol.wl_subsurface.set_position, &.{ .{ .int = 0 }, .{ .int = top } });
    }

    const size = sizeOf(place);
    if (size[0] <= 0 or size[1] <= 0) return;
    if (!std.meta.eql(l.asked, size)) l.changeSize(size);
    l.across = l.window.width;
    l.renderer.ask(.{
        .width = l.pixels(size[0]),
        .height = l.pixels(size[1]),
        .points = size,
        .room = @max(l.pixels(size[0]), l.pixels(@intFromFloat(l.window.width))),
        .blurred = if (blurred) |b| l.region(b) else null,
    });
}

fn changeSize(l: *Layer, size: [2]i32) void {
    l.asked = size;
    l.visibility.renew(system.clock.now(l.io));
    if (!l.renderer.keeps()) return;
    // Stretched, rather than beside what lies behind the window.
    l.stretch(size);
    l.shown = size;
    l.display.request(l.surface, protocol.wl_surface.commit, &.{});
}

fn sizeOf(place: nanoui.ui.Rect) [2]i32 {
    return .{ @intFromFloat(place.w), @intFromFloat(place.h) };
}

fn pixels(l: *const Layer, points: i32) u32 {
    return @intCast(@divTrunc(@as(i64, points) * l.window.scale120 + 60, 120));
}

fn region(l: *const Layer, b: Blurred) Blur.Region {
    const scale = @as(f32, @floatFromInt(l.window.scale120)) / 120;
    return .{
        .x = b.at.x * scale,
        .y = (b.at.y - @as(f32, @floatFromInt(l.top))) * scale,
        .w = b.at.w * scale,
        .h = b.at.h * scale,
        .radius = b.radius * scale,
        .strength = b.strength,
        .light = b.light,
    };
}

pub fn measure(l: *Layer) void {
    l.stats = .{};
    l.shown_at = null;
}

pub fn present(l: *Layer) void {
    // Taken by the window's next frame.
    if (l.travel == .together) return l.window.redraw();
    // Drawn before the window changed, one is stretched to what it is now.
    while (l.renderer.takeReady()) |slot| if (l.give(slot, l.asked)) {
        l.shown = l.asked;
    };
    l.display.flush();
}

/// To the compositor, to show in `size` points.
fn give(l: *Layer, slot: *Renderer.Slot, size: [2]i32) bool {
    const d = l.display;
    while (l.renderer.takeRetired()) |id| d.request(id, protocol.wl_buffer.destroy, &.{});

    const b = &slot.buffer;
    if (slot.wl_buffer == 0) slot.wl_buffer = l.import(b) catch |e| {
        std.log.err("video: the picture can't be shown: {t}", .{e});
        return false;
    };
    d.request(l.surface, protocol.wl_surface.attach, &.{ .{ .object = slot.wl_buffer }, .{ .int = 0 }, .{ .int = 0 } });
    d.request(l.surface, protocol.wl_surface.damage_buffer, &.{ .{ .int = 0 }, .{ .int = 0 }, .{ .int = @intCast(b.width) }, .{ .int = @intCast(b.height) } });
    d.request(l.viewport, protocol.wp_viewport.set_source, &.{ .{ .fixed = 0 }, .{ .fixed = 0 }, .{ .fixed = @floatFromInt(slot.look.width) }, .{ .fixed = @floatFromInt(slot.look.height) } });
    l.stretch(size);
    if (l.stats != null) l.askWhenPresented(onPresented);
    if (l.visibility.gave(system.clock.now(l.io))) l.askForNext();
    l.renderer.setSeen(l.visibility.seen);
    d.request(l.surface, protocol.wl_surface.commit, &.{});
    return true;
}

fn stretch(l: *Layer, size: [2]i32) void {
    l.display.request(l.viewport, protocol.wp_viewport.set_destination, &.{ .{ .int = size[0] }, .{ .int = size[1] } });
}

fn askWhenPresented(l: *Layer, comptime answer: fn (l: *Layer, e: client.Event) void) void {
    if (l.globals.presentation == 0) return;
    const id = l.display.make(client.handler(Layer, l, answer)) catch return;
    l.display.request(l.globals.presentation, protocol.wp_presentation.feedback, &.{ .{ .object = l.surface }, .{ .new_id = id } });
}

fn askForNext(l: *Layer) void {
    const id = l.display.make(client.handler(Layer, l, onNextWanted)) catch return;
    l.display.request(l.surface, protocol.wl_surface.frame, &.{.{ .new_id = id }});
    if (!l.visibility.seen) l.askWhenPresented(onSeenAfterAll);
}

/// See `Screen.unseenFor`.
pub fn unseenFor(l: *const Layer) f64 {
    // Slow to ask and not showing it look the same without `onSeenAfterAll`.
    if (l.globals.presentation == 0) return 0;
    return l.visibility.unseenFor(system.clock.now(l.io));
}

/// See `Screen.show`.
pub fn show(l: *Layer, picture: Picture) void {
    l.renderer.show(picture);
    if (picture == .last) l.askAgain();
}

/// Has the picture on screen asked after, when no other comes to be.
fn askAgain(l: *Layer) void {
    if (!l.visibility.gave(system.clock.now(l.io))) return;
    l.askForNext();
    l.display.request(l.surface, protocol.wl_surface.commit, &.{});
    l.display.flush();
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
    const was_seen = l.visibility.seen;
    l.visibility.asked(system.clock.now(l.io));
    if (l.visibility.seen) {
        l.renderer.setSeen(true);
        if (!was_seen) if (l.seen_again) |callback| callback.run();
        return;
    }
    // Out of sight still gets a picture now and then: how soon it is asked
    // after tells when the window is back.
    if (l.renderer.keeps()) l.askAgain() else l.renderer.drawAgain();
}

/// A compositor may show the window and still be slow to ask.
fn onSeenAfterAll(l: *Layer, e: client.Event) void {
    if (e.opcode != protocol.wp_presentation_feedback.event.presented) return;
    l.visibility.renew(system.clock.now(l.io));
    if (l.seen_again) |callback| callback.run();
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
