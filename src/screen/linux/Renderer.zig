const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const system = @import("zeno-system");
const Blur = @import("Blur.zig");
const Gpu = @import("Gpu.zig");
const RenderNodes = @import("RenderNodes.zig");
const Stats = @import("../Stats.zig");

/// mpv's pictures, drawn on a thread of their own into buffers the compositor
/// shows without a copy. The main thread takes each finished one and gives it
/// back when the compositor lets go of it.
const Renderer = @This();

const slot_count = 4;

pub const Slot = struct {
    state: enum { empty, free, drawing, ready, shown } = .empty,
    buffer: Gpu.Buffer = undefined,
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
width: u32 = 0,
height: u32 = 0,
blurred: ?Blur.Region = null,
/// While nobody sees the window, only what `redraw` asks for is drawn.
seen: bool = true,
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

/// In pixels. For any change to the video's place: as many pixels may have
/// come to cover another part of the window, and a paused picture is only
/// put there by being drawn again.
pub fn resize(r: *Renderer, width: u32, height: u32) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.width = width;
    r.height = height;
    r.askRedraw();
}

pub fn blur(r: *Renderer, region: ?Blur.Region) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (std.meta.eql(r.blurred, region)) return;
    r.blurred = region;
    r.askRedraw();
}

/// Stops drawing what nobody sees, or goes on with it. mpv plays on.
pub fn setSeen(r: *Renderer, seen: bool) void {
    r.monitor.lock();
    defer r.monitor.unlock();
    if (r.seen == seen) return;
    r.seen = seen;
    if (seen) r.askRedraw();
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
    stats.width = r.width;
    stats.height = r.height;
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
        if (!due and !turn.redraw) continue;
        if (!turn.seen and !turn.redraw) {
            drawing.skip();
            continue;
        }

        const slot = r.acquire(&gpu) orelse continue;
        const b = &slot.buffer;
        drawing.draw(.{ .id = b.fbo, .width = b.width, .height = b.height });
        if (r.blurredNow()) |region| if (shader) |*s| s.draw(&gpu, b, region);
        gpu.gl.glFlush();
        r.finish(slot);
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

const Turn = struct { updated: bool, redraw: bool, seen: bool };

/// Waits for something to draw, and somewhere to; null to quit. mpv is heard
/// even without a buffer: the main thread may wait for an answer from it, and
/// only that thread gives buffers back.
fn nextTurn(r: *Renderer) ?Turn {
    r.monitor.lock();
    defer r.monitor.unlock();
    while (!r.updated and !(r.redraw and r.hasRoom()) and !r.quit) r.monitor.wait();
    if (r.quit) return null;

    defer r.updated = false;
    return .{ .updated = r.updated, .redraw = r.redraw, .seen = r.seen };
}

fn blurredNow(r: *Renderer) ?Blur.Region {
    r.monitor.lock();
    defer r.monitor.unlock();
    return r.blurred;
}

fn finish(r: *Renderer, slot: *Slot) void {
    {
        r.monitor.lock();
        defer r.monitor.unlock();
        r.drawn += 1;
        slot.order = r.drawn;
        slot.state = .ready;
    }
    r.ready.run();
}

/// A free buffer of the wanted size. Null while there is no size yet, or when
/// the compositor holds them all: then the picture is drawn once it lets go.
fn acquire(r: *Renderer, gpu: *Gpu) ?*Slot {
    r.monitor.lock();
    defer r.monitor.unlock();
    r.redraw = false;
    if (r.width == 0 or r.height == 0) return null;

    const slot = r.fitting() orelse made: {
        const s = r.spare() orelse {
            if (!r.starving) r.starved += 1;
            r.starving = true;
            r.redraw = true;
            return null;
        };
        r.retire(gpu, s);
        s.buffer = gpu.createBuffer(r.width, r.height) catch |e| {
            std.log.err("video: no {d}x{d} buffer: {t}", .{ r.width, r.height, e });
            return null;
        };
        break :made s;
    };
    r.starving = false;
    slot.state = .drawing;
    return slot;
}

fn hasRoom(r: *const Renderer) bool {
    for (&r.slots) |*s| if (s.state == .free or s.state == .empty) return true;
    return false;
}

fn fitting(r: *Renderer) ?*Slot {
    for (&r.slots) |*s|
        if (s.state == .free and s.buffer.width == r.width and s.buffer.height == r.height) return s;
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

test "a paused picture is drawn again when the same pixels cover another part of the window" {
    var r: Renderer = .{ .client = undefined, .ready = undefined, .nodes = undefined, .offered = &.{}, .monitor = .{ .io = std.testing.io } };
    r.resize(2560, 1440);
    r.redraw = false;
    r.resize(2560, 1440);
    try std.testing.expect(r.redraw);
}
