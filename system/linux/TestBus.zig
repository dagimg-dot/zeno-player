const std = @import("std");
const SdBus = @import("SdBus.zig");

const io = std.testing.io;

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

/// For tests: a bus nothing else is on, which all that opens the session's
/// gets in its place. The system's is not to be opened in a test at all.
const TestBus = @This();

daemon: std.process.Child,
lib: SdBus,

pub fn start() !TestBus {
    const lib = SdBus.load() catch return error.SkipZigTest;
    var buf: [64]u8 = undefined;
    const address = try std.fmt.bufPrintSentinel(&buf, "unix:abstract=zeno-test-{d}", .{std.os.linux.getpid()}, 0);
    var option: [80]u8 = undefined;
    const daemon = std.process.spawn(io, .{
        .argv = &.{ "dbus-daemon", "--session", "--nofork", try std.fmt.bufPrint(&option, "--address={s}", .{address}) },
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch return error.SkipZigTest;
    _ = setenv("DBUS_SESSION_BUS_ADDRESS", address, 1);
    return .{ .daemon = daemon, .lib = lib };
}

pub fn stop(t: *TestBus) void {
    t.daemon.kill(io);
}

/// The caller closes it.
pub fn connect(t: *const TestBus) !*SdBus.Bus {
    var opened: ?*SdBus.Bus = null;
    // The daemon may still be starting.
    for (0..500) |_| {
        if (t.lib.sd_bus_open_user(&opened) >= 0) return opened.?;
        try io.sleep(.fromMilliseconds(10), .awake);
    }
    return error.NoBus;
}
