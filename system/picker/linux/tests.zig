const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const TestBus = @import("../../linux/TestBus.zig");
const picker = @import("../root.zig");

const check = SdBus.check;
const io = std.testing.io;
const expect = std.testing.expect;

/// A desktop's file chooser that takes what it is asked, and never answers.
const Chooser = struct {
    lib: *const SdBus,
    asked: std.atomic.Value(bool) = .init(false),
    closing: std.atomic.Value(bool) = .init(false),

    const interface = [_]SdBus.Entry{ .start, .method("OpenFile", "ssa{sv}", "o", onOpen), .end };

    fn onOpen(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const c: *Chooser = @ptrCast(@alignCast(ctx));
        c.asked.store(true, .release);
        return c.lib.sd_bus_reply_method_return(m, "o", "/org/freedesktop/portal/desktop/request/one");
    }

    fn serve(c: *Chooser, bus: *SdBus.Bus) void {
        while (!c.closing.load(.acquire)) {
            if (c.lib.sd_bus_process(bus, null) == 0) _ = c.lib.sd_bus_wait(bus, 10 * std.time.us_per_ms);
        }
        _ = c.lib.sd_bus_flush_close_unref(bus);
    }
};

fn soon(flag: *std.atomic.Value(bool)) !void {
    for (0..500) |_| {
        if (flag.load(.acquire)) return;
        try io.sleep(.fromMilliseconds(10), .awake);
    }
    return error.TooLate;
}

fn set(flag: *std.atomic.Value(bool)) void {
    flag.store(true, .release);
}

test "a file chooser that crashes is not waited for" {
    var bus: TestBus = try .start();
    defer bus.stop();
    var chooser: Chooser = .{ .lib = &bus.lib };
    const served = try bus.connect();
    try check(bus.lib.sd_bus_add_object_vtable(served, null, "/org/freedesktop/portal/desktop", "org.freedesktop.portal.FileChooser", &Chooser.interface, &chooser));
    try check(bus.lib.sd_bus_request_name(served, "org.freedesktop.portal.Desktop", 0));
    const thread: std.Thread = try .spawn(.{}, Chooser.serve, .{ &chooser, served });

    var done: std.atomic.Value(bool) = .init(false);
    const request: *picker.Request = try .create(std.heap.smp_allocator, .{ .title = "Open files" }, .of(&done, set));
    const asked = soon(&chooser.asked);
    // Others come and go all the time.
    _ = bus.lib.sd_bus_flush_close_unref(try bus.connect());
    try io.sleep(.fromMilliseconds(100), .awake);
    const waited = !done.load(.acquire);

    set(&chooser.closing);
    thread.join();
    try asked;
    try expect(waited);
    try soon(&done);
    defer request.destroy();
    try std.testing.expectEqual(picker.Request.Failure.no_answer, request.failed.?);
}
