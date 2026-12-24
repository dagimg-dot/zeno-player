const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const system = @import("zeno-system");
const Decoder = @import("StillDecoder.zig");
const Picture = @import("Previews.zig").Picture;
const Worker = @import("Worker.zig");

/// A small picture of each video in a list. An mpv of their own makes them
/// one by one, and only of those the last frame showed: of a thousand files
/// the ones out of sight cost nothing.
///
/// Each frame that shows any calls `begin`, `of` for each, and `finish`.
const Thumbnails = @This();

pub const Look = union(enum) {
    /// Not made yet.
    coming,
    /// There is none to be had.
    none,
    picture: Picture,
};

/// Pixels across and down.
const size = [2]u32{ 288, 160 };
/// So many are kept, in some 20 MB.
const most = 120;
/// Percent into the video: most begin in black, or with a name.
const moment = 10;
/// Seconds for one file: a drive may have to spin up, but one that hangs
/// mustn't take the rest with it.
const patience = 10;

const Kept = struct {
    picture: ?Picture,
    /// The last frame that showed it.
    shown: u64,
};

const Made = struct {
    path: [:0]u8,
    pixels: ?mpv.Drawing.Pixels,
};

gpa: std.mem.Allocator,
/// Called on the thumbnails' thread when there is a new one.
ready: ?core.Callback = null,
kept: std.StringArrayHashMapUnmanaged(Kept) = .empty,
frame: u64 = 0,
made: u64 = 0,
/// By the frame being built.
asked: std.ArrayList([:0]u8) = .empty,

worker: Worker,
/// Guarded by the worker's monitor, as all below. The next one first.
wanted: std.ArrayList([:0]u8) = .empty,
/// Being made, and `wanted` no more.
current: ?[:0]u8 = null,
fresh: std.ArrayList(Made) = .empty,

pub fn init(gpa: std.mem.Allocator, io: std.Io) Thumbnails {
    return .{ .gpa = gpa, .worker = .init(io) };
}

pub fn deinit(t: *Thumbnails) void {
    t.worker.end();
    for (t.kept.keys(), t.kept.values()) |path, kept| t.drop(path, kept);
    t.kept.deinit(t.gpa);
    for (t.fresh.items) |made| {
        t.gpa.free(made.path);
        if (made.pixels) |pixels| t.gpa.free(pixels.bytes);
    }
    t.fresh.deinit(t.gpa);
    for ([_]*std.ArrayList([:0]u8){ &t.asked, &t.wanted }) |list| {
        t.clear(list);
        list.deinit(t.gpa);
    }
}

fn clear(t: *Thumbnails, list: *std.ArrayList([:0]u8)) void {
    for (list.items) |path| t.gpa.free(path);
    list.clearRetainingCapacity();
}

fn drop(t: *Thumbnails, path: []const u8, kept: Kept) void {
    if (kept.picture) |picture| t.gpa.free(picture.pixels.bytes);
    // As it was allocated, with its end.
    t.gpa.free(path.ptr[0..path.len :0]);
}

pub fn begin(t: *Thumbnails) void {
    t.frame += 1;
    t.worker.monitor.lock();
    defer t.worker.monitor.unlock();
    for (t.fresh.items) |made| t.keep(made);
    t.fresh.clearRetainingCapacity();
}

fn keep(t: *Thumbnails, made: Made) void {
    const picture: ?Picture = if (made.pixels) |pixels| .{ .pixels = pixels, .serial = t.made } else null;
    t.made += 1;
    const kept: Kept = .{ .picture = picture, .shown = t.frame };
    const place = t.kept.getOrPut(t.gpa, made.path) catch return t.drop(made.path, kept);
    if (place.found_existing) return t.drop(made.path, kept);
    place.value_ptr.* = kept;
}

/// Its picture is good until the next `finish`.
pub fn of(t: *Thumbnails, path: []const u8) Look {
    if (core.media.kindOf(path) != .video or core.uri.isLink(path)) return .none;
    if (t.kept.getPtr(path)) |kept| {
        kept.shown = t.frame;
        return if (kept.picture) |picture| .{ .picture = picture } else .none;
    }
    const copy = t.gpa.dupeSentinel(u8, path, 0) catch return .coming;
    t.asked.append(t.gpa, copy) catch t.gpa.free(copy);
    return .coming;
}

pub fn finish(t: *Thumbnails) void {
    while (t.kept.count() > most) if (!t.forgetOldest()) break;
    {
        t.worker.monitor.lock();
        defer t.worker.monitor.unlock();
        std.mem.swap(std.ArrayList([:0]u8), &t.asked, &t.wanted);
        if (t.current) |current| for (t.wanted.items, 0..) |path, i| if (std.mem.eql(u8, path, current)) {
            t.gpa.free(t.wanted.orderedRemove(i));
            break;
        };
        for (t.fresh.items) |made| for (t.wanted.items, 0..) |path, i| if (std.mem.eql(u8, path, made.path)) {
            t.gpa.free(t.wanted.orderedRemove(i));
            break;
        };
    }
    t.clear(&t.asked);
    if (t.wantsAny()) t.worker.call(t, run);
}

fn wantsAny(t: *Thumbnails) bool {
    t.worker.monitor.lock();
    defer t.worker.monitor.unlock();
    return t.wanted.items.len > 0;
}

/// False when all that are kept are in sight.
fn forgetOldest(t: *Thumbnails) bool {
    var oldest: usize = 0;
    for (t.kept.values(), 0..) |kept, i| if (kept.shown < t.kept.values()[oldest].shown) {
        oldest = i;
    };
    const path, const kept = .{ t.kept.keys()[oldest], t.kept.values()[oldest] };
    if (kept.shown == t.frame) return false;
    t.kept.swapRemoveAt(oldest);
    t.drop(path, kept);
    return true;
}

fn run(t: *Thumbnails) void {
    var decoder = Decoder.init(.{ .filling = size }, .of(&t.worker, Worker.wake)) catch |e| {
        // It stays "running", so that it isn't tried again in every frame.
        std.log.warn("thumbnails: {t}", .{e});
        return;
    };
    defer decoder.deinit();
    while (t.next()) |path| t.hand(path, t.make(&decoder, path));
}

fn next(t: *Thumbnails) ?[:0]u8 {
    t.worker.monitor.lock();
    defer t.worker.monitor.unlock();
    while (t.wanted.items.len == 0) if (!t.worker.rest()) return null;
    if (t.worker.quit) return null;
    t.current = t.wanted.orderedRemove(0);
    return t.current;
}

fn make(t: *Thumbnails, decoder: *Decoder, path: [:0]const u8) ?mpv.Drawing.Pixels {
    const io = t.worker.monitor.io;
    const until = system.clock.now(io) + patience;
    decoder.open(path, moment);
    while (true) {
        if (decoder.poll()) |picture_size| if (decoder.draw(t.gpa, picture_size)) |pixels| return pixels;
        if (decoder.failed) return null;
        t.worker.monitor.lock();
        defer t.worker.monitor.unlock();
        while (!t.worker.woken) {
            if (t.worker.quit or system.clock.now(io) > until) return null;
            _ = t.worker.monitor.waitFor(1);
        }
        t.worker.woken = false;
        if (t.worker.quit) return null;
    }
}

fn hand(t: *Thumbnails, path: [:0]u8, pixels: ?mpv.Drawing.Pixels) void {
    {
        t.worker.monitor.lock();
        defer t.worker.monitor.unlock();
        t.current = null;
        t.fresh.append(t.gpa, .{ .path = path, .pixels = pixels }) catch {
            t.gpa.free(path);
            if (pixels) |p| t.gpa.free(p.bytes);
        };
    }
    if (t.ready) |ready| ready.run();
}
