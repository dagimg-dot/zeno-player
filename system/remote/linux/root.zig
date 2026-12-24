const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const Mpris = @import("Mpris.zig");
const Remote = @import("../root.zig").Remote;

const linux = std.os.linux;
const check = SdBus.check;
const forever = std.math.maxInt(u64);

/// The thread's connection to the desktop, and the way to wake it.
pub const Link = struct {
    bell: linux.fd_t,

    pub fn init() error{NoEventFd}!Link {
        const result = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
        if (linux.errno(result) != .SUCCESS) return error.NoEventFd;
        return .{ .bell = @intCast(result) };
    }

    pub fn deinit(link: *Link) void {
        _ = linux.close(link.bell);
    }

    pub fn wake(link: *Link) void {
        const one: u64 = 1;
        _ = linux.write(link.bell, @ptrCast(&one), @sizeOf(u64));
    }

    /// Returns when the remote is closing.
    pub fn serve(link: *Link, remote: *Remote) !void {
        const lib: SdBus = try .load();
        var opened: ?*SdBus.Bus = null;
        try check(lib.sd_bus_open_user(&opened));
        const bus = opened.?;
        defer _ = lib.sd_bus_flush_close_unref(bus);

        var mpris: Mpris = .{ .lib = &lib, .bus = bus, .remote = remote };
        try mpris.publish();
        while (true) {
            while (try SdBus.more(lib.sd_bus_process(bus, null))) {}
            const news = remote.takeNews();
            if (news.closing) return;
            try mpris.announce(news);
            try link.wait(&lib, bus);
        }
    }

    fn wait(link: *Link, lib: *const SdBus, bus: *SdBus.Bus) !void {
        const fd = lib.sd_bus_get_fd(bus);
        const events = lib.sd_bus_get_events(bus);
        try check(fd);
        try check(events);
        var until: u64 = 0;
        try check(lib.sd_bus_get_timeout(bus, &until));
        var ready = [_]std.posix.pollfd{
            .{ .fd = fd, .events = @intCast(events), .revents = 0 },
            .{ .fd = link.bell, .events = linux.POLL.IN, .revents = 0 },
        };
        // Zero when it has read more than it was asked to handle.
        _ = try std.posix.poll(&ready, switch (until) {
            0 => 0,
            forever => -1,
            else => 100,
        });
        var rung: u64 = 0;
        if (ready[1].revents != 0) _ = linux.read(link.bell, @ptrCast(&rung), @sizeOf(u64));
    }
};

test {
    _ = Mpris;
    _ = @import("tests.zig");
}
