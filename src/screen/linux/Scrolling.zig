const std = @import("std");
const nanoui = @import("nanoui");
const client = @import("client.zig");
const protocol = @import("protocol.zig");
const TestWindow = @import("TestWindow.zig");

const pointer = protocol.wl_pointer;

/// What wheels and touchpads scroll, in both of Zeno's windows. nanoui's
/// Wayland backend doesn't hear a touchpad's fingers go sideways or lift, nor
/// which way they really go. This listens in its place, on a pointer of its
/// own. A box that scrolls moves as it did; one that reads the scrolling
/// itself gets the fingers in `input.scroll`, to the right and up, with
/// `input.scroll_phase`.
const Scrolling = @This();

/// Points for a wheel's notch, as nanoui has it.
const line = 48;

app: *nanoui.App,
/// The surface the pointer is on, or 0.
over: u32 = 0,
now: Frame = .{},
fingers: enum { up, on_list, on_view } = .up,
/// The axes the fingers have moved on since they touched.
moving: [2]bool = .{ false, false },

/// What came since the last `frame` event. Down and to the right are more.
const Frame = struct {
    source: ?u32 = null,
    points: [2]f64 = .{ 0, 0 },
    notches: ?f64 = null,
    /// The desktop scrolls against the fingers.
    inverted: [2]bool = .{ false, false },
    stopped: [2]bool = .{ false, false },
};

/// `s` must stay where it is from here on.
pub fn init(s: *Scrolling, app: *nanoui.App) !void {
    s.* = .{ .app = app };
    const d = app.display_conn orelse return error.NoWayland;
    // Before version 5 events come one by one, and nanoui's own way does.
    if (d.pointer == 0 or d.seat_version < 5) return;
    var seat = d.seat_cb orelse return;
    const own = try d.make(client.handler(Scrolling, s, onPointer));
    d.request(d.seat, protocol.wl_seat.get_pointer, &.{.{ .new_id = own }});
    d.flush();
    seat.pointer_scroll = struct {
        fn ignore(_: *anyopaque, _: f64, _: bool) void {}
    }.ignore;
    d.seat_cb = seat;
}

fn onPointer(s: *Scrolling, e: client.Event) void {
    var r = e.reader();
    switch (e.opcode) {
        pointer.event.enter => {
            _ = r.uint();
            s.over = r.uint();
        },
        pointer.event.leave => {
            s.lift();
            s.over = 0;
        },
        // It rests while two fingers scroll: one that moves it means they
        // lifted, should the desktop not have said so.
        pointer.event.motion => s.lift(),
        pointer.event.axis_source => s.now.source = r.uint(),
        pointer.event.axis => {
            _ = r.uint();
            if (axisOf(r.uint())) |axis| s.now.points[axis] += r.fixed();
        },
        pointer.event.axis_relative_direction => if (axisOf(r.uint())) |axis| {
            s.now.inverted[axis] = r.uint() == pointer.inverted;
        },
        pointer.event.axis_stop => {
            _ = r.uint();
            if (axisOf(r.uint())) |axis| s.now.stopped[axis] = true;
        },
        // Whichever of the two the seat's version has.
        pointer.event.axis_discrete => s.turn(r.uint(), @floatFromInt(r.int())),
        pointer.event.axis_value120 => s.turn(r.uint(), @as(f64, @floatFromInt(r.int())) / 120),
        pointer.event.frame => {
            const now = s.now;
            s.now = .{};
            if (s.surface()) |on| s.scroll(on, now);
        },
        else => {},
    }
}

fn axisOf(number: u32) ?usize {
    return if (number < 2) number else null;
}

fn turn(s: *Scrolling, axis: u32, notches: f64) void {
    if (axis == pointer.vertical) s.now.notches = (s.now.notches orelse 0) + notches;
}

fn surface(s: *const Scrolling) ?*client.Surface {
    if (s.over == 0) return null;
    for (s.app.windows.items) |w| if (w.wl_surface == s.over) return w.surface;
    return null;
}

fn scroll(s: *Scrolling, on: *client.Surface, now: Frame) void {
    const down = now.points[pointer.vertical];
    const in = &on.ctx.input;
    // The other source is a trackpoint, or whatever a remote desktop passes
    // on: with notches that is a wheel.
    const slides = now.notches == null and (now.source == pointer.finger or now.source == pointer.continuous);
    if (!slides) {
        const points = if (now.notches) |notches| notches * line else down;
        if (points == 0) return;
        if (!on.ctx.wheelAt()) return on.scroll(points, false);
        in.scroll.y -= @floatCast(points);
        return on.requestFrame();
    }
    const began = s.fingers == .up;
    for (&s.moving, now.points, now.stopped) |*moving, points, stopped| moving.* = (moving.* or points != 0) and !stopped;
    const lifted = std.mem.eql(bool, &s.moving, &.{ false, false });
    if (began) {
        if (lifted) return;
        s.fingers = if (on.ctx.wheelAt()) .on_view else .on_list;
    }
    if (s.fingers == .on_list) {
        if (down != 0) on.scroll(down, false);
        if (lifted) s.fingers = .up;
        return;
    }
    in.scroll.x += alongFingers(now, pointer.horizontal);
    in.scroll.y -= alongFingers(now, pointer.vertical);
    // Several may come before a frame is drawn: it is to see the end of a
    // swipe rather than its middle, and the start of one as well.
    if (in.scroll_phase == .none) in.scroll_phase = if (began) .began else .changed;
    if (lifted) s.lift() else on.requestFrame();
}

fn alongFingers(now: Frame, axis: usize) f32 {
    const points: f32 = @floatCast(now.points[axis]);
    return if (now.inverted[axis]) -points else points;
}

/// The fingers lifted, or the pointer is taken from under them.
fn lift(s: *Scrolling) void {
    defer {
        s.fingers = .up;
        s.moving = .{ false, false };
    }
    if (s.fingers != .on_view) return;
    const on = s.surface() orelse return;
    on.ctx.input.scroll_phase = .ended;
    on.requestFrame();
}

/// The upper half reads the scrolling itself, the lower half is a list.
const Halves = struct {
    scrolled: nanoui.ui.Point = .{},
    phase: nanoui.ui.ScrollPhase = .none,

    fn draw(h: *Halves, c: *nanoui.ui.Context) void {
        h.scrolled = c.input.scroll;
        h.phase = c.input.scroll_phase;
        const ui = nanoui.ui;
        const all = ui.div(c).column().sizeFull();
        defer all.end();
        ui.key(c, "reads");
        ui.div(c).wFull().h(100).wheel().end();
        ui.key(c, "list");
        const list = ui.div(c).column().wFull().h(100).scrollY();
        defer list.end();
        ui.div(c).wFull().h(1000).end();
    }
};

const Tried = struct {
    window: TestWindow,
    view: Halves,
    s: Scrolling,

    const surface_id = 7;

    fn init(t: *Tried, y: f32) !void {
        t.view = .{};
        try t.window.init(.init(&t.view, Halves.draw), .{ .w = 200, .h = 200 });
        t.window.window.wl_surface = surface_id;
        t.s = .{ .app = &t.window.app };
        t.window.surface.resized(.{ .w = 200, .h = 200 }, 1);
        t.window.surface.ctx.input.mouse = .{ .x = 100, .y = y };
        for (0..2) |_| t.window.surface.frame();
        t.send(pointer.event.enter, .{ 1, surface_id, 0, 0 });
    }

    fn send(t: *Tried, opcode: u16, args: anytype) void {
        var body: [args.len]u32 = undefined;
        inline for (args, &body) |arg, *to| to.* = @bitCast(@as(i32, arg));
        onPointer(&t.s, .{ .object = 0, .opcode = opcode, .body = std.mem.sliceAsBytes(&body) });
    }

    /// The desktop scrolls against the fingers, as most do.
    fn slide(t: *Tried, right: i32, down: i32) void {
        t.send(pointer.event.axis_source, .{pointer.finger});
        for ([_]i32{ pointer.horizontal, pointer.vertical }, [_]i32{ right, down }) |axis, points| if (points != 0) {
            t.send(pointer.event.axis_relative_direction, .{ axis, pointer.inverted });
            t.send(pointer.event.axis, .{ 0, axis, -points * 256 });
        };
        t.send(pointer.event.frame, .{});
    }

    fn stop(t: *Tried, axis: i32) void {
        t.send(pointer.event.axis_source, .{pointer.finger});
        t.send(pointer.event.axis_stop, .{ 0, axis });
        t.send(pointer.event.frame, .{});
    }

    fn list(t: *Tried) f32 {
        var it = t.window.surface.ctx.scroll.valueIterator();
        while (it.next()) |offset| if (offset.* != 0) return offset.*;
        return 0;
    }

    fn expectSeen(t: *Tried, phase: nanoui.ui.ScrollPhase, right: f32, up: f32) !void {
        t.window.surface.frame();
        try std.testing.expectEqual(phase, t.view.phase);
        try std.testing.expectEqual(nanoui.ui.Point{ .x = right, .y = up }, t.view.scrolled);
    }
};

test "a view that reads the scrolling is told where the fingers go, and when they lift" {
    var t: Tried = undefined;
    try t.init(50);
    defer t.window.deinit();
    // Two before a frame is drawn: none is lost.
    t.slide(3, 0);
    t.slide(4, -2);
    try t.expectSeen(.began, 7, 2);
    t.slide(0, -5);
    try t.expectSeen(.changed, 0, 5);
    // One way stops, and the fingers go on the other.
    t.stop(pointer.horizontal);
    try t.expectSeen(.changed, 0, 0);
    t.slide(0, 6);
    t.stop(pointer.vertical);
    try t.expectSeen(.ended, 0, -6);
    try t.expectSeen(.none, 0, 0);

    // Not told that they lifted, the pointer moving says as much.
    t.slide(9, 0);
    try t.expectSeen(.began, 9, 0);
    t.send(pointer.event.motion, .{ 0, 100 * 256, 50 * 256 });
    try t.expectSeen(.ended, 0, 0);

    // And so does the pointer leaving.
    t.slide(9, 0);
    try t.expectSeen(.began, 9, 0);
    t.send(pointer.event.leave, .{ 1, Tried.surface_id });
    try std.testing.expectEqual(.ended, t.window.surface.ctx.input.scroll_phase);
    try std.testing.expectEqual(0, t.list());
}

test "a list scrolls the way the desktop has it" {
    var t: Tried = undefined;
    try t.init(150);
    defer t.window.deinit();
    t.slide(0, -30);
    try t.expectSeen(.none, 0, 0);
    try std.testing.expectEqual(30, t.list());
    t.stop(pointer.vertical);
    try std.testing.expectEqual(.up, t.s.fingers);
}

test "a wheel turns lines, over a list and over a view that reads it" {
    for ([_]f32{ 50, 150 }, [_]f32{ -96, 0 }, [_]f32{ 0, 96 }) |y, read, scrolled| {
        var t: Tried = undefined;
        try t.init(y);
        defer t.window.deinit();
        // Two before a frame is drawn, as when it is spun. The second comes
        // from another computer.
        for ([_]i32{ 0, pointer.continuous }) |source| {
            t.send(pointer.event.axis_source, .{source});
            t.send(pointer.event.axis_value120, .{ pointer.vertical, 120 });
            t.send(pointer.event.axis, .{ 0, pointer.vertical, 15 * 256 });
            t.send(pointer.event.frame, .{});
        }
        try t.expectSeen(.none, 0, read);
        try std.testing.expectEqual(scrolled, t.list());
    }
}
