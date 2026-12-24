const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const power = @import("../root.zig");

const check = SdBus.check;
const Answer = power.Answer;
const Move = power.Move;

/// Asks logind, or elogind where there is no systemd, to put the computer to
/// sleep or shut it down:
/// https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html
pub fn obey(_: std.Io, order: power.Order) Answer {
    return attempt(order) catch |e| {
        std.log.warn("power: {t}", .{e});
        return .no;
    };
}

fn attempt(order: power.Order) !Answer {
    const lib: SdBus = try .load();
    var opened: ?*SdBus.Bus = null;
    try check(switch (order) {
        .ask, .go => lib.sd_bus_open_system(&opened),
        .warn => lib.sd_bus_open_user(&opened),
        .run => unreachable,
    });
    const system: System = .{ .lib = &lib, .bus = opened.? };
    defer _ = lib.sd_bus_flush_close_unref(system.bus);
    return system.obey(order);
}

/// logind and the desktop's notifications, on whichever bus it is given.
pub const System = struct {
    lib: *const SdBus,
    bus: *SdBus.Bus,

    const logind = "org.freedesktop.login1";
    const manager = "/org/freedesktop/login1";
    const manager_interface = "org.freedesktop.login1.Manager";
    const patience = 5 * std.time.us_per_s;

    pub fn obey(s: System, order: power.Order) !Answer {
        switch (order) {
            .ask => |move| return s.can(move),
            .go => |move| {
                s.go(move) catch {
                    // It says only that it was refused; asking says why.
                    const why = try s.can(move);
                    return if (why == .yes) .no else why;
                };
                return .yes;
            },
            .warn => |words| {
                try s.warn(words);
                return .yes;
            },
            .run => unreachable,
        }
    }

    fn can(s: System, move: Move) !Answer {
        const reply = try s.call(try s.message(switch (move) {
            .sleep => "CanSuspend",
            .shut_down => "CanPowerOff",
        }));
        defer _ = s.lib.sd_bus_message_unref(reply);
        var said: ?[*:0]const u8 = null;
        try check(s.lib.sd_bus_message_read(reply, "s", &said));
        const word = std.mem.span(said.?);
        if (std.mem.eql(u8, word, "yes")) return .yes;
        // "inhibited", and in newer versions "inhibitor-blocked" too.
        if (std.mem.startsWith(u8, word, "inhibit")) return .{ .held = try s.holder(move) };
        // The rest are "na", "no", and those that want a password, which
        // nobody may be awake to give.
        return .no;
    }

    fn go(s: System, move: Move) !void {
        const m = try s.message(switch (move) {
            .sleep => "Suspend",
            .shut_down => "PowerOff",
        });
        const ask_for_password: c_int = 0;
        try check(s.lib.sd_bus_message_append(m, "b", ask_for_password));
        _ = s.lib.sd_bus_message_unref(try s.call(m));
    }

    /// The first program that keeps the computer from `move`.
    fn holder(s: System, move: Move) !Answer.Name {
        const what = switch (move) {
            .sleep => "sleep",
            .shut_down => "shutdown",
        };
        const lib = s.lib;
        const reply = try s.call(try s.message("ListInhibitors"));
        defer _ = lib.sd_bus_message_unref(reply);
        try check(lib.sd_bus_message_enter_container(reply, 'a', "(ssssuu)"));
        while (true) {
            var from: ?[*:0]const u8 = null;
            var who: ?[*:0]const u8 = null;
            var why: ?[*:0]const u8 = null;
            var mode: ?[*:0]const u8 = null;
            var ids: [2]u32 = undefined;
            if (!try SdBus.more(lib.sd_bus_message_read(reply, "(ssssuu)", &from, &who, &why, &mode, &ids[0], &ids[1]))) return .init("Another program");
            // The others only delay it.
            if (!std.mem.startsWith(u8, std.mem.span(mode.?), "block")) continue;
            var kept = std.mem.splitScalar(u8, std.mem.span(from.?), ':');
            while (kept.next()) |one| if (std.mem.eql(u8, one, what)) return .init(std.mem.span(who.?));
        }
    }

    fn warn(s: System, words: power.Order.Words) !void {
        var made: ?*SdBus.Message = null;
        const name = "org.freedesktop.Notifications";
        try check(s.lib.sd_bus_message_new_method_call(s.bus, &made, name, "/org/freedesktop/Notifications", name, "Notify"));
        const instead_of: u32 = 0;
        const none: c_int = 0;
        const milliseconds: i32 = 60_000;
        try check(s.lib.sd_bus_message_append(made.?, "susssasa{sv}i", "Zeno Player", instead_of, "zeno-player", words.title.ptr, words.detail.ptr, none, none, milliseconds));
        _ = s.lib.sd_bus_message_unref(try s.call(made.?));
    }

    fn message(s: System, member: [:0]const u8) !*SdBus.Message {
        var made: ?*SdBus.Message = null;
        try check(s.lib.sd_bus_message_new_method_call(s.bus, &made, logind, manager, manager_interface, member));
        return made.?;
    }

    fn call(s: System, m: *SdBus.Message) !*SdBus.Message {
        defer _ = s.lib.sd_bus_message_unref(m);
        var reply: ?*SdBus.Message = null;
        try check(s.lib.sd_bus_call(s.bus, m, patience, null, &reply));
        return reply.?;
    }
};
