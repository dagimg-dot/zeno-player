const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const system = @import("zeno-system");
const Blur = @import("Blur.zig");
const Gpu = @import("Gpu.zig");
const Picture = @import("../picture.zig").Picture;
const RenderNodes = @import("RenderNodes.zig");
const Stats = @import("../Stats.zig");

/// mpv's pictures, drawn on a thread of their own into buffers the compositor
/// shows without a copy. The main thread takes each finished one and gives it
/// back when the compositor lets go of it.
const Renderer = @This();

const slot_count = 4;
/// Seconds. mpv has pictures drawn no more ahead of their time.
const most_early = 0.1;

/// What a picture is to be like.
pub const Look = struct {
    /// In pixels.
    width: u32 = 0,
    height: u32 = 0,
    /// The same in points, for whoever places it: as many pixels may have
    /// come to cover another part of the window.
    points: [2]i32 = .{ 0, 0 },
    /// Pixels a buffer is to have room for beside each other. Pictures only
    /// as wide as they are would each need new ones while the width changes.
    room: u32 = 0,
    blurred: ?Blur.Region = null,
};

pub const Slot = struct {
    /// A picture is `held` until its time comes.
    state: enum { empty, free, drawing, held, ready, shown } = .empty,
    /// From the left it holds a picture like `look`, and then nothing to show.
    buffer: Gpu.Buffer = undefined,
    look: Look = .{},
    /// The compositor's name for the buffer; the main thread's to set.
    wl_buffer: u32 = 0,
    order: u64 = 0,
};

client: mpv.Client,
/// Called on the video thread when a picture is ready.
ready: core.Callback,
nodes: RenderNodes,
offered: []const u64,
thread: std.Thread = undefined,

/// Guards all below.
monitor: system.Monitor,
slots: [slot_count]Slot = @splat(.{}),
/// The compositor's names for buffers that are gone.
retired: [16]u32 = undefined,
retired_len: usize = 0,
look: Look = .{},
/// The window moves with the pictures: each is wanted as soon as it is asked
/// for, even if that has the film's next one seen before its time.
hurried: bool = false,
held_until: f64 = 0,
/// While nobody sees the window, only what `redraw` asks for is drawn.
seen: bool = true,
picture: Picture = .current,
updated: bool = false,
redraw: bool = false,
quit: bool = false,
started: ?anyerror!void = null,
/// The compositor holds all buffers, and a picture waits for one.
starving: bool = false,
drawn: u64 = 0,
starved: u64 = 0,
/// `drawn` and `starved` when measuring began.
drawn_before: u64 = 0,
starved_before: u64 = 0,

pub fn start(r: *Renderer) !void {
    r.thread = try std.Thread.spawn(.{}, run, .{r});
    r.monitor.lock();
    while (r.started == null) r.monitor.wait();
    const result = r.started.?;
    r.monitor.unlock();

    result catch |e| {
        r.thread.join();
        return e;
    };
}

pub fn stop(r: *Renderer) void {
    {
        r.monitor.lock();
        defer r.monitor.unlock();
        r.quit = true;
        r.monitor.signal();
    }
    r.thread.join();
}

/// Has the picture there is now drawn again too: a paused one would never
/// change otherwise.
pub fn ask(r: *Renderer, look: Look) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (std.meta.eql(r.look, look)) return;
    r.look = look;
    r.askRedraw();
}

pub fn hurry(r: *Renderer, on: bool) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.hurried = on;
}

/// Stops drawing what nobody sees, or goes on with it. mpv plays on.
pub fn setSeen(r: *Renderer, seen: bool) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (r.seen == seen) return;
    r.seen = seen;
    if (seen) r.askRedraw();
}

/// Once it returns, nothing else gets to the screen.
pub fn show(r: *Renderer, picture: Picture) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (picture == .current and r.picture != .current) r.askRedraw();
    r.picture = picture;
}

/// Whether what is on screen stays, for want of a picture.
pub fn keeps(r: *Renderer) bool {
    r.monitor.lock();
    defer r.monitor.unlock();
    return r.picture != .current;
}

/// Draws the picture there is now, seen or not.
pub fn drawAgain(r: *Renderer) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.askRedraw();
}

fn askRedraw(r: *Renderer) void {
    r.redraw = true;
    r.monitor.signal();
}

/// The oldest finished picture, now the compositor's until `release`.
pub fn takeReady(r: *Renderer) ?*Slot {
    r.monitor.lock();
    defer r.monitor.unlock();
    var oldest: ?*Slot = null;
    for (&r.slots) |*s| if (s.state == .ready) {
        if (oldest == null or s.order < oldest.?.order) oldest = s;
    };
    if (oldest) |s| s.state = .shown;
    return oldest;
}

/// The last finished picture, as `takeReady`. Those before it are never shown.
pub fn takeNewest(r: *Renderer) ?*Slot {
    r.monitor.lock();
    defer r.monitor.unlock();
    var newest: ?*Slot = null;
    for (&r.slots) |*s| if (s.state == .ready) {
        s.state = .free;
        if (newest == null or s.order > newest.?.order) newest = s;
    };
    if (newest) |s| s.state = .shown;
    r.monitor.signal();
    return newest;
}

pub fn release(r: *Renderer, wl_buffer: u32) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    for (&r.slots) |*s| if (s.state == .shown and s.wl_buffer == wl_buffer) {
        s.state = .free;
        r.monitor.signal();
    };
}

/// A name for the compositor to forget.
pub fn takeRetired(r: *Renderer) ?u32 {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (r.retired_len == 0) return null;
    r.retired_len -= 1;
    return r.retired[r.retired_len];
}

pub fn measure(r: *Renderer) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.drawn_before = r.drawn;
    r.starved_before = r.starved;
}

pub fn count(r: *Renderer, stats: *Stats) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    stats.width = r.look.width;
    stats.height = r.look.height;
    stats.drawn = r.drawn - r.drawn_before;
    stats.starved = r.starved - r.starved_before;
}

fn onUpdate(r: *Renderer) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.updated = true;
    r.monitor.signal();
}

fn run(r: *Renderer) void {
    var gpu = r.openGpu() catch |e| return r.report(e);
    defer gpu.deinit();
    const drawing = mpv.Drawing.openGl(r.client, Gpu.procAddress, gpu.fd) catch |e| return r.report(e);
    defer drawing.deinit();
    drawing.listen(.of(r, onUpdate));
    var shader: ?Blur = Blur.init(&gpu) catch |e| none: {
        std.log.warn("video: no blur behind the controls: {t}", .{e});
        break :none null;
    };
    defer if (shader) |*s| s.deinit(&gpu);
    defer for (&r.slots) |*s| if (s.state != .empty) gpu.destroyBuffer(&s.buffer);
    r.report({});

    while (r.nextTurn()) |turn| {
        const due = turn.updated and drawing.due();
        // mpv has the next one drawn only once the last one's time has come.
        if (due or turn.ripe) r.handOver();
        if (!due and !turn.redraw) continue;
        const wanted = if (turn.keeps) r.gotNext(due and drawing.hasNew()) else turn.seen or turn.redraw;
        if (!wanted) {
            drawing.skip();
            continue;
        }

        const slot = r.acquire(&gpu) orelse continue;
        const b = &slot.buffer;
        const early = if (due) drawing.early() else 0;
        const drawn_at = system.clock.now(r.monitor.io);
        drawing.draw(.{ .id = b.fbo, .width = slot.look.width, .height = slot.look.height });
        if (slot.look.blurred) |region| if (shader) |*s| s.draw(&gpu, b, region);
        gpu.gl.glFlush();
        r.finish(slot, drawn_at + @min(early, most_early));
    }
}

fn openGpu(r: *const Renderer) !Gpu {
    var why: anyerror = error.NoRenderNode;
    for (0..r.nodes.count) |i| {
        const node = r.nodes.at(i);
        return Gpu.initSure(node, r.offered) catch |e| {
            std.log.info("video: {s} won't do: {t}", .{ node, e });
            why = e;
            continue;
        };
    }
    return why;
}

fn report(r: *Renderer, result: anyerror!void) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.started = result;
    r.monitor.signal();
}

const Turn = struct {
    updated: bool,
    redraw: bool,
    seen: bool,
    keeps: bool,
    /// The time of the picture held has come.
    ripe: bool,
};

/// Waits for something to draw, and somewhere to; null to quit. mpv is heard
/// even without a buffer: the main thread may wait for an answer from it, and
/// only that thread gives buffers back.
fn nextTurn(r: *Renderer) ?Turn {
    r.monitor.lock();
    defer r.monitor.unlock();
    while (!r.quit) {
        const held = r.heldSlot() != null;
        const left = if (held) r.held_until - system.clock.now(r.monitor.io) else 0;
        const turn: Turn = .{
            .updated = r.updated,
            // Drawn again before its time, the picture held would be seen early.
            .redraw = r.redraw and r.picture == .current and (!held or r.hurried),
            .seen = r.seen,
            .keeps = r.picture != .current,
            .ripe = held and left <= 0,
        };
        if (turn.updated or turn.ripe or turn.redraw and r.hasRoom()) {
            r.updated = false;
            return turn;
        }
        if (held) _ = r.monitor.waitFor(left) else r.monitor.wait();
    }
    return null;
}

/// True when a `new` picture is the one waited for.
fn gotNext(r: *Renderer, new: bool) bool {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (new and r.picture == .next) r.picture = .current;
    return r.picture == .current;
}

/// `seen_at` is when it is to be seen.
fn finish(r: *Renderer, slot: *Slot, seen_at: f64) void {
    {
        r.monitor.lock();
        defer r.monitor.unlock();
        // It may have been drawn after mpv lost its picture, and be black.
        if (r.picture != .current) {
            slot.state = .free;
            return;
        }
        r.drawn += 1;
        slot.order = r.drawn;
        slot.state = .held;
        r.held_until = seen_at;
        if (!r.hurried and seen_at > system.clock.now(r.monitor.io)) return;
    }
    r.handOver();
}

/// Gives the picture held to the main thread.
fn handOver(r: *Renderer) void {
    {
        r.monitor.lock();
        defer r.monitor.unlock();
        const slot = r.heldSlot() orelse return;
        slot.state = .ready;
    }
    r.ready.run();
}

fn heldSlot(r: *Renderer) ?*Slot {
    for (&r.slots) |*s| if (s.state == .held) return s;
    return null;
}

/// A free buffer of the wanted size. Null while there is no size yet, or when
/// the compositor holds them all: then the picture is drawn once it lets go.
fn acquire(r: *Renderer, gpu: *Gpu) ?*Slot {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.redraw = false;
    // The same picture, about to be drawn as it is wanted now.
    if (r.heldSlot()) |old| old.state = .free;
    if (r.look.width == 0 or r.look.height == 0) return null;

    const slot = r.fitting() orelse made: {
        const s = r.spare() orelse {
            if (!r.starving) r.starved += 1;
            r.starving = true;
            r.redraw = true;
            return null;
        };
        r.retire(gpu, s);
        s.buffer = gpu.createBuffer(r.look.room, r.look.height) catch |e| {
            std.log.err("video: no {d}x{d} buffer: {t}", .{ r.look.room, r.look.height, e });
            return null;
        };
        break :made s;
    };
    r.starving = false;
    slot.state = .drawing;
    slot.look = r.look;
    return slot;
}

fn hasRoom(r: *const Renderer) bool {
    for (&r.slots) |*s| if (s.state == .free or s.state == .empty) return true;
    return false;
}

fn fitting(r: *Renderer) ?*Slot {
    for (&r.slots) |*s|
        if (s.state == .free and s.buffer.width == r.look.room and s.buffer.height == r.look.height) return s;
    return null;
}

/// One with a buffer of another size before an empty one: it holds memory.
fn spare(r: *Renderer) ?*Slot {
    var empty: ?*Slot = null;
    for (&r.slots) |*s| switch (s.state) {
        .free => return s,
        .empty => empty = empty orelse s,
        else => {},
    };
    return empty;
}

fn retire(r: *Renderer, gpu: *Gpu, s: *Slot) void {
    if (s.state == .empty) return;
    if (s.wl_buffer != 0 and r.retired_len < r.retired.len) {
        r.retired[r.retired_len] = s.wl_buffer;
        r.retired_len += 1;
    }
    gpu.destroyBuffer(&s.buffer);
    s.* = .{};
}

const Test = struct {
    fn call(_: ?*anyopaque) callconv(.c) void {}

    fn renderer() Renderer {
        return .{ .client = undefined, .ready = .{ .ctx = null, .call = call }, .nodes = undefined, .offered = &.{}, .monitor = .{ .io = std.testing.io } };
    }

    fn drawn(r: *Renderer, slot: usize, early: f64) void {
        r.slots[slot].state = .drawing;
        r.finish(&r.slots[slot], system.clock.now(std.testing.io) + early);
    }
};

test "a paused picture is drawn again when the same pixels cover another part of the window" {
    var r = Test.renderer();
    r.ask(.{ .width = 2560, .height = 1440, .room = 2560, .points = .{ 2560, 1440 } });
    r.redraw = false;
    r.ask(.{ .width = 2560, .height = 1440, .room = 2560, .points = .{ 1280, 720 } });
    try std.testing.expect(r.redraw);
    r.redraw = false;
    r.ask(r.look);
    try std.testing.expect(!r.redraw);
}

test "a picture is given on when its time comes, and what else is asked for waits for that" {
    const expect = std.testing.expect;
    var r = Test.renderer();
    const began = system.clock.now(std.testing.io);
    Test.drawn(&r, 0, 0.03);
    r.askRedraw();
    try expect(r.takeReady() == null);

    const turn = r.nextTurn().?;
    try expect(turn.ripe and !turn.redraw);
    try expect(system.clock.now(std.testing.io) - began >= 0.03);
    r.handOver();
    try expect(r.takeReady() == &r.slots[0]);
    try expect(r.nextTurn().?.redraw);
}

test "while the window moves with the pictures, none waits for its time" {
    const expect = std.testing.expect;
    var r = Test.renderer();
    Test.drawn(&r, 0, 10);
    try expect(r.takeNewest() == null);
    r.hurry(true);
    r.askRedraw();
    try expect(r.nextTurn().?.redraw);

    r.slots[0].state = .free;
    Test.drawn(&r, 1, 10);
    Test.drawn(&r, 2, 10);
    try expect(r.takeNewest() == &r.slots[2]);
    try expect(r.slots[1].state == .free);
}

test "a picture kept on screen gives way to nothing but mpv's next" {
    const expect = std.testing.expect;
    var r = Test.renderer();
    r.show(.last);
    // Begun before mpv lost its picture, and black.
    Test.drawn(&r, 0, 0);
    try expect(r.takeReady() == null and r.slots[0].state == .free);
    r.ask(.{ .width = 1280, .height = 720, .points = .{ 1280, 720 } });
    r.onUpdate();
    const turn = r.nextTurn().?;
    try expect(turn.keeps and !turn.redraw);
    try expect(!r.gotNext(true));

    r.show(.next);
    try expect(!r.gotNext(false) and r.keeps());
    try expect(r.gotNext(true) and !r.keeps());
    try expect(r.nextTurn().?.redraw);
}

test "a picture kept on screen gives way to the next file at once" {
    var r = Test.renderer();
    r.show(.last);
    r.redraw = false;
    r.show(.current);
    try std.testing.expect(r.nextTurn().?.redraw);
}
