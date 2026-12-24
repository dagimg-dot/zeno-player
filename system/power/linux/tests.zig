const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const TestBus = @import("../../linux/TestBus.zig");
const System = @import("root.zig").System;
const power = @import("../root.zig");

const check = SdBus.check;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A logind, and a desktop's notifications, that only write down what they
/// are asked, on a bus of their own. The real one is on the system's bus,
/// which no test opens.
const Pretend = struct {
    private: TestBus,
    served: *SdBus.Bus,
    asking: *SdBus.Bus,
    thread: std.Thread,
    closing: std.atomic.Value(bool) = .init(false),

    /// What it answers to whether it can.
    can: [*:0]const u8 = "yes",
    refuses: bool = false,
    slept: u32 = 0,
    shut_down: u32 = 0,
    wanted_password: bool = false,
    shown: [64]u8 = @splat(0),

    fn open(p: *Pretend) !void {
        p.* = .{ .private = try .start(), .served = undefined, .asking = undefined, .thread = undefined };
        errdefer p.private.stop();
        const lib = &p.private.lib;
        p.served = try p.private.connect();
        errdefer _ = lib.sd_bus_flush_close_unref(p.served);
        try check(lib.sd_bus_add_object_vtable(p.served, null, "/org/freedesktop/login1", "org.freedesktop.login1.Manager", &logind, p));
        try check(lib.sd_bus_add_object_vtable(p.served, null, "/org/freedesktop/Notifications", "org.freedesktop.Notifications", &notifications, p));
        try check(lib.sd_bus_request_name(p.served, "org.freedesktop.login1", 0));
        try check(lib.sd_bus_request_name(p.served, "org.freedesktop.Notifications", 0));
        p.asking = try p.private.connect();
        errdefer _ = lib.sd_bus_flush_close_unref(p.asking);
        p.thread = try .spawn(.{}, serve, .{p});
    }

    fn close(p: *Pretend) void {
        p.closing.store(true, .monotonic);
        p.thread.join();
        for ([_]*SdBus.Bus{ p.asking, p.served }) |bus| _ = p.private.lib.sd_bus_flush_close_unref(bus);
        p.private.stop();
    }

    fn serve(p: *Pretend) void {
        const lib = &p.private.lib;
        while (!p.closing.load(.monotonic)) {
            if (lib.sd_bus_process(p.served, null) == 0) _ = lib.sd_bus_wait(p.served, 10 * std.time.us_per_ms);
        }
    }

    fn system(p: *Pretend) System {
        return .{ .lib = &p.private.lib, .bus = p.asking };
    }

    const logind = [_]SdBus.Entry{
        .start,
        .method("CanSuspend", "", "s", onCan),
        .method("CanPowerOff", "", "s", onCan),
        .method("Suspend", "b", "", onGo),
        .method("PowerOff", "b", "", onGo),
        .method("ListInhibitors", "", "a(ssssuu)", onList),
        .end,
    };
    const notifications = [_]SdBus.Entry{ .start, .method("Notify", "susssasa{sv}i", "u", onNotify), .end };

    fn of(ctx: ?*anyopaque) *Pretend {
        return @ptrCast(@alignCast(ctx));
    }

    fn onCan(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const p = of(ctx);
        return p.private.lib.sd_bus_reply_method_return(m, "s", p.can);
    }

    fn onGo(m: *SdBus.Message, ctx: ?*anyopaque, err: *SdBus.Error) callconv(.c) c_int {
        const p = of(ctx);
        const lib = &p.private.lib;
        if (p.refuses) return lib.sd_bus_error_set(err, "org.freedesktop.DBus.Error.InteractiveAuthorizationRequired", "No.");
        var password: c_int = 1;
        if (lib.sd_bus_message_read(m, "b", &password) < 0) return -1;
        p.wanted_password = p.wanted_password or password != 0;
        const member = std.mem.span(lib.sd_bus_message_get_member(m).?);
        if (std.mem.eql(u8, member, "Suspend")) p.slept += 1 else p.shut_down += 1;
        return lib.sd_bus_reply_method_return(m, "");
    }

    fn onList(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const id: u32 = 1000;
        const n: c_int = 3;
        return of(ctx).private.lib.sd_bus_reply_method_return(
            m,
            "a(ssssuu)",
            n,
            "sleep",
            "Network",
            "To say goodbye",
            "delay",
            id,
            id,
            "handle-power-key:shutdown",
            "Updates",
            "Half done",
            "block",
            id,
            id,
            "sleep:idle",
            "Coffee",
            "Until later",
            "block",
            id,
            id,
        );
    }

    fn onNotify(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const p = of(ctx);
        const lib = &p.private.lib;
        var words: [4]?[*:0]const u8 = undefined;
        var id: u32 = 0;
        if (lib.sd_bus_message_read(m, "susss", &words[0], &id, &words[1], &words[2], &words[3]) < 0) return -1;
        _ = std.fmt.bufPrint(&p.shown, "{s}: {s}", .{ words[2].?, words[3].? }) catch return -1;
        return lib.sd_bus_reply_method_return(m, "u", id);
    }
};

test "the computer sleeps and shuts down when told to, and asks nobody for a password" {
    var p: Pretend = undefined;
    try p.open();
    defer p.close();
    try expectEqual(.yes, try p.system().obey(.{ .ask = .sleep }));
    try expectEqual(0, p.slept + p.shut_down);
    try expectEqual(.yes, try p.system().obey(.{ .go = .sleep }));
    try expectEqual(1, p.slept);
    try expectEqual(.yes, try p.system().obey(.{ .go = .shut_down }));
    try expectEqual(1, p.shut_down);
    try expect(!p.wanted_password);
}

test "what keeps the computer awake is named, by what it really keeps" {
    var p: Pretend = undefined;
    try p.open();
    defer p.close();
    for ([_][*:0]const u8{ "inhibited", "inhibitor-blocked" }) |word| {
        p.can = word;
        const sleep = try p.system().obey(.{ .ask = .sleep });
        try expectEqualStrings("Coffee", sleep.held.slice());
        const off = try p.system().obey(.{ .ask = .shut_down });
        try expectEqualStrings("Updates", off.held.slice());
    }
    p.refuses = true;
    const refused = try p.system().obey(.{ .go = .sleep });
    try expectEqualStrings("Coffee", refused.held.slice());
    try expectEqual(0, p.slept);
}

test "a computer that can't, or wants a password first, says no" {
    var p: Pretend = undefined;
    try p.open();
    defer p.close();
    for ([_][*:0]const u8{ "na", "no", "challenge", "challenge-inhibitor-blocked" }) |word| {
        p.can = word;
        try expectEqual(.no, try p.system().obey(.{ .ask = .sleep }));
    }
    // It said yes, and refuses all the same.
    p.can = "yes";
    p.refuses = true;
    try expectEqual(.no, try p.system().obey(.{ .go = .shut_down }));
}

test "a warning shows on the desktop" {
    var p: Pretend = undefined;
    try p.open();
    defer p.close();
    try expectEqual(.yes, try p.system().obey(.{ .warn = .{ .title = "Sleeping soon", .detail = "Cancel it" } }));
    try expectEqualStrings("Sleeping soon: Cancel it", std.mem.sliceTo(&p.shown, 0));
}
