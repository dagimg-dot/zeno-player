const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const Decoder = @import("StillDecoder.zig");
const Worker = @import("Worker.zig");

/// Small pictures of the file at any time, for the seek bar. A second mpv
/// makes them on a thread of its own, which starts with the first request
/// and quits after a while without one: a file nobody seeks in costs nothing.
const Previews = @This();

pub const max_side = 400;

pub const Picture = struct {
    pixels: mpv.Drawing.Pixels,
    /// No two pictures share one.
    serial: u64,
};

gpa: std.mem.Allocator,
/// Called on the previews' thread when there is a new picture.
ready: ?core.Callback = null,
/// What the main thread is drawing; the worker never touches it.
shown: ?Picture = null,
/// `shown` is of the file before, and only the frame being drawn may still
/// need it.
outdated: bool = false,

worker: Worker,
/// Guarded by the worker's monitor, as all below.
path: ?[:0]u8 = null,
/// Counted up with each file, so that the worker sees `path` change.
file: u64 = 0,
wanted: ?f64 = null,
asked: ?f64 = null,
fresh: ?Picture = null,
made: u64 = 0,

pub fn init(gpa: std.mem.Allocator, io: std.Io) Previews {
    return .{ .gpa = gpa, .worker = .init(io) };
}

pub fn deinit(p: *Previews) void {
    p.worker.end();
    if (p.path) |path| p.gpa.free(path);
    p.drop(&p.fresh);
    p.drop(&p.shown);
}

fn drop(p: *Previews, picture: *?Picture) void {
    if (picture.*) |old| p.gpa.free(old.pixels.bytes);
    picture.* = null;
}

pub fn setFile(p: *Previews, path: ?[]const u8) void {
    const copy = if (path) |new| p.gpa.dupeSentinel(u8, new, 0) catch null else null;

    p.worker.monitor.lock();
    defer p.worker.monitor.unlock();
    if (p.path) |old| p.gpa.free(old);
    p.path = copy;
    p.file += 1;
    p.wanted = null;
    p.asked = null;
    p.drop(&p.fresh);
    p.outdated = true;
    p.worker.monitor.signal();
}

/// Only the latest request counts. Asked again for the same moment, as in
/// every frame the pointer rests, it does nothing: a new picture draws a
/// frame, which would ask for another.
pub fn request(p: *Previews, seconds: f64) void {
    {
        p.worker.monitor.lock();
        defer p.worker.monitor.unlock();
        if (p.path == null or p.asked == seconds) return;
        p.asked = seconds;
        p.wanted = seconds;
    }
    p.worker.call(p, run);
}

/// The newest picture of the file, good until the next call.
pub fn latest(p: *Previews) ?Picture {
    p.worker.monitor.lock();
    defer p.worker.monitor.unlock();
    if (p.fresh != null or p.outdated) {
        p.drop(&p.shown);
        p.shown = p.fresh;
        p.fresh = null;
        p.outdated = false;
    }
    return p.shown;
}

fn run(p: *Previews) void {
    var decoder = Decoder.init(.{ .whole = max_side }, .of(&p.worker, Worker.wake)) catch |e| {
        // It stays "running", so that it isn't tried again for every move of the mouse.
        std.log.warn("seek preview: {t}", .{e});
        return;
    };
    defer decoder.deinit();

    var file: u64 = 0;
    while (p.nextJob(&file)) |job| {
        if (job.path) |path| {
            defer p.gpa.free(path);
            decoder.open(path, 0);
        }
        if (job.seconds) |seconds| decoder.want(seconds);

        const size = decoder.poll() orelse continue;
        const pixels = decoder.draw(p.gpa, size) orelse continue;
        if (!p.publish(pixels, file)) p.gpa.free(pixels.bytes);
    }
}

const Job = struct {
    /// Another file to open; the worker's to free.
    path: ?[:0]u8 = null,
    seconds: ?f64 = null,
};

fn nextJob(p: *Previews, file: *u64) ?Job {
    p.worker.monitor.lock();
    defer p.worker.monitor.unlock();
    while (!p.worker.woken and p.wanted == null and p.file == file.*) if (!p.worker.rest()) return null;
    if (p.worker.quit) return null;

    p.worker.woken = false;
    var job: Job = .{ .seconds = p.wanted };
    p.wanted = null;
    if (p.file != file.*) {
        file.* = p.file;
        if (p.path) |path| job.path = p.gpa.dupeSentinel(u8, path, 0) catch null;
    }
    return job;
}

/// False when the file changed while its picture was being drawn.
fn publish(p: *Previews, pixels: mpv.Drawing.Pixels, file: u64) bool {
    {
        p.worker.monitor.lock();
        defer p.worker.monitor.unlock();
        if (p.file != file) return false;
        p.drop(&p.fresh);
        p.made += 1;
        p.fresh = .{ .pixels = pixels, .serial = p.made };
    }
    if (p.ready) |ready| ready.run();
    return true;
}

test "a picture asked for while the last worker still leaves doesn't wait for good" {
    const gpa = std.heap.page_allocator;
    const io = std.testing.io;
    // Not the test's own: should it wait for good after all, its threads keep them.
    const p = try gpa.create(Previews);
    p.* = .init(gpa, io);
    p.setFile("no such file");
    p.worker.thread = try std.Thread.spawn(.{}, struct {
        fn leave(leaving: *Previews) void {
            leaving.worker.monitor.io.sleep(.fromMilliseconds(50), .awake) catch {};
            leaving.worker.wake();
        }
    }.leave, .{p});

    const asked = try gpa.create(std.atomic.Value(bool));
    asked.* = .init(false);
    const asking = try std.Thread.spawn(.{}, struct {
        fn ask(previews: *Previews, done: *std.atomic.Value(bool)) void {
            previews.request(1);
            done.store(true, .release);
        }
    }.ask, .{ p, asked });
    for (0..500) |_| {
        if (asked.load(.acquire)) break;
        try io.sleep(.fromMilliseconds(10), .awake);
    } else return error.WaitsForGood;

    asking.join();
    p.deinit();
    gpa.destroy(p);
    gpa.destroy(asked);
}
