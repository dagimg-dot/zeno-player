const std = @import("std");

/// A lock with a condition to wait for.
const Monitor = @This();

io: std.Io,
mutex: std.Io.Mutex = .init,
condition: std.Io.Condition = .init,

pub fn lock(m: *Monitor) void {
    m.mutex.lockUncancelable(m.io);
}

pub fn unlock(m: *Monitor) void {
    m.mutex.unlock(m.io);
}

pub fn signal(m: *Monitor) void {
    m.condition.signal(m.io);
}

pub fn wait(m: *Monitor) void {
    m.condition.waitUncancelable(m.io, &m.mutex);
}

/// False when `seconds` went by without a signal.
pub fn waitFor(m: *Monitor, seconds: f64) bool {
    m.condition.waitTimeout(m.io, &m.mutex, .{ .duration = .{ .raw = .fromNanoseconds(@intFromFloat(seconds * std.time.ns_per_s)), .clock = .awake } }) catch |e| switch (e) {
        error.Timeout => return false,
        error.Canceled => return true,
    };
    return true;
}

test "a signal wakes the thread that waits, and silence runs out" {
    const Shared = struct {
        monitor: Monitor,
        ready: bool = false,

        fn finish(s: *@This()) void {
            s.monitor.lock();
            defer s.monitor.unlock();
            s.ready = true;
            s.monitor.signal();
        }
    };
    var s: Shared = .{ .monitor = .{ .io = std.testing.io } };
    const thread = try std.Thread.spawn(.{}, Shared.finish, .{&s});
    defer thread.join();

    s.monitor.lock();
    defer s.monitor.unlock();
    while (!s.ready) s.monitor.wait();
    try std.testing.expect(!s.monitor.waitFor(0));
}
