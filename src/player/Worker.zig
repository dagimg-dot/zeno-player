const std = @import("std");
const system = @import("zeno-system");

/// A thread that comes with the first work and leaves when there has been
/// none for a while. What there is to do is its owner's.
const Worker = @This();

const idle_seconds = 15;

/// Guards the owner's work as well as all below but `thread`.
monitor: system.Monitor,
thread: ?std.Thread = null,
running: bool = false,
/// Something the thread waits for besides new work has happened.
woken: bool = false,
quit: bool = false,

pub fn init(io: std.Io) Worker {
    return .{ .monitor = .{ .io = io } };
}

/// The thread is gone when it returns.
pub fn end(w: *Worker) void {
    {
        w.monitor.lock();
        defer w.monitor.unlock();
        w.quit = true;
        w.monitor.signal();
    }
    if (w.thread) |thread| thread.join();
    w.thread = null;
}

/// Has new work seen to: by the thread there is, or by one that starts with
/// `run`. For the main thread, without the lock.
pub fn call(w: *Worker, owner: anytype, comptime run: fn (@TypeOf(owner)) void) void {
    {
        w.monitor.lock();
        defer w.monitor.unlock();
        if (w.running) return w.monitor.signal();
        w.running = true;
    }

    // The last one, if any, has quit for want of work. Its mpv may still call
    // `wake` on its way out, so nobody waits for it with the lock held.
    if (w.thread) |thread| thread.join();
    w.thread = std.Thread.spawn(.{}, run, .{owner}) catch |e| {
        std.log.warn("pictures: {t}", .{e});
        w.thread = null;
        w.monitor.lock();
        defer w.monitor.unlock();
        w.running = false;
        return;
    };
}

/// From any thread, without the lock.
pub fn wake(w: *Worker) void {
    w.monitor.lock();
    defer w.monitor.unlock();
    w.woken = true;
    w.monitor.signal();
}

/// For the thread, with the lock, when it has nothing to do. False when it is
/// to leave.
pub fn rest(w: *Worker) bool {
    if (w.quit) return false;
    if (w.monitor.waitFor(idle_seconds)) return !w.quit;
    w.running = false;
    return false;
}
