const std = @import("std");
const core = @import("zeno-core");
const system = @import("zeno-system");

const history = system.history;

/// Saves where files were left, and the playlist, on a thread of its own: a
/// busy disk may take seconds, and the window would stand still for them. The
/// thread comes with something to save, and leaves when all of it is.
const Saver = @This();

const Place = struct {
    path: []const u8,
    /// Null forgets it.
    seconds: ?f64,
};

gpa: std.mem.Allocator,
/// The folder they are kept in.
dir: []const u8,
/// Seconds a disk is waited for on the way out. While a large file is copied
/// one save alone can take five.
patience: f64 = 20,
/// For the main thread only.
thread: ?std.Thread = null,
monitor: system.Monitor,
/// Guarded by the monitor, as all below. Each stays until it is in the file,
/// so that `position` never answers with an older one.
places: std.ArrayList(Place) = .empty,
playlist: ?[]const u8 = null,
saving: bool = false,

pub fn init(gpa: std.mem.Allocator, io: std.Io, dir: []const u8) Saver {
    return .{ .gpa = gpa, .dir = dir, .monitor = .{ .io = io } };
}

/// Waits for the disk, however long it takes.
pub fn deinit(s: *Saver) void {
    if (s.thread) |thread| thread.join();
    s.places.deinit(s.gpa);
}

/// Waits until all is saved. False when the disk took too long, and the thread
/// is still waiting for it.
pub fn finish(s: *Saver) bool {
    const io = s.monitor.io;
    const until = system.clock.now(io) + s.patience;
    s.monitor.lock();
    defer s.monitor.unlock();
    while (s.saving) {
        const left = until - system.clock.now(io);
        if (left <= 0) return false;
        _ = s.monitor.waitFor(left);
    }
    return true;
}

pub fn isSaving(s: *Saver) bool {
    s.monitor.lock();
    defer s.monitor.unlock();
    return s.saving;
}

pub fn position(s: *Saver, path: []const u8) ?f64 {
    {
        s.monitor.lock();
        defer s.monitor.unlock();
        if (s.waiting(path)) |place| return place.seconds;
    }
    return history.position(s.monitor.io, s.gpa, s.dir, path);
}

fn waiting(s: *Saver, path: []const u8) ?*Place {
    return for (s.places.items) |*place| {
        if (std.mem.eql(u8, place.path, path)) break place;
    } else null;
}

pub fn setPosition(s: *Saver, path: []const u8, seconds: ?f64) error{OutOfMemory}!void {
    {
        s.monitor.lock();
        defer s.monitor.unlock();
        if (s.waiting(path)) |place| {
            place.seconds = seconds;
        } else {
            const copy = try s.gpa.dupe(u8, path);
            errdefer s.gpa.free(copy);
            try s.places.append(s.gpa, .{ .path = copy, .seconds = seconds });
        }
    }
    s.start();
}

pub fn saveSession(s: *Saver, paths: []const [:0]const u8, names: *const core.LinkNames, current: ?usize) error{OutOfMemory}!void {
    var out: std.Io.Writer.Allocating = .init(s.gpa);
    defer out.deinit();
    core.session.write(&out.writer, paths, names, current) catch return error.OutOfMemory;
    const text = try out.toOwnedSlice();
    {
        s.monitor.lock();
        defer s.monitor.unlock();
        if (s.playlist) |older| s.gpa.free(older);
        s.playlist = text;
    }
    s.start();
}

fn start(s: *Saver) void {
    {
        s.monitor.lock();
        defer s.monitor.unlock();
        if (s.saving) return;
        s.saving = true;
    }
    // The last one has nothing left to do.
    if (s.thread) |thread| thread.join();
    s.thread = std.Thread.spawn(.{}, run, .{s}) catch {
        s.thread = null;
        return s.run();
    };
}

fn run(s: *Saver) void {
    s.monitor.lock();
    defer s.monitor.unlock();
    while (true) {
        if (s.places.items.len > 0) s.saveFirstPlace() else if (s.playlist != null) s.savePlaylist() else break;
    }
    s.saving = false;
    s.monitor.signal();
}

/// With the lock, which is open while the disk is waited for.
fn saveFirstPlace(s: *Saver) void {
    const place = s.places.items[0];
    {
        s.monitor.unlock();
        defer s.monitor.lock();
        history.setPosition(s.monitor.io, s.gpa, s.dir, place.path, place.seconds) catch |e|
            std.log.warn("the position couldn't be saved: {t}", .{e});
    }
    // The file may have been left somewhere else in the meantime.
    if (!std.meta.eql(s.places.items[0].seconds, place.seconds)) return;
    s.gpa.free(s.places.orderedRemove(0).path);
}

/// As `saveFirstPlace`.
fn savePlaylist(s: *Saver) void {
    const text = s.playlist.?;
    s.playlist = null;
    s.monitor.unlock();
    defer s.monitor.lock();
    defer s.gpa.free(text);
    history.saveSession(s.monitor.io, s.gpa, s.dir, text) catch |e|
        std.log.warn("the playlist couldn't be saved: {t}", .{e});
}
