const std = @import("std");

/// Seconds that only go forward, from no particular moment.
pub fn now(io: std.Io) f64 {
    return seconds(io, .awake);
}

/// The same, but it goes on while the computer sleeps.
pub fn evenAsleep(io: std.Io) f64 {
    return seconds(io, .boot);
}

/// Processor time this program has used.
pub fn cpu(io: std.Io) f64 {
    return seconds(io, .cpu_process);
}

fn seconds(io: std.Io, clock: std.Io.Clock) f64 {
    return @as(f64, @floatFromInt(clock.now(io).toNanoseconds())) / std.time.ns_per_s;
}

test "the clock goes forward" {
    const before = now(std.testing.io);
    try std.testing.expect(now(std.testing.io) >= before);
    try std.testing.expect(evenAsleep(std.testing.io) >= before);
    try std.testing.expect(cpu(std.testing.io) >= 0);
}
