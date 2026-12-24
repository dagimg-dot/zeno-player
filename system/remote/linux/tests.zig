const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const Remote = @import("../root.zig").Remote;

const check = SdBus.check;
const io = std.testing.io;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

/// A desktop of our own: a bus nothing else is on, and an app on it that
/// controls players as playerctl does.
const Desktop = struct {
    daemon: std.process.Child,
    lib: SdBus,
    bus: *SdBus.Bus,
    changed: usize = 0,
    seeked: ?i64 = null,

    const zeno = "org.mpris.MediaPlayer2.zeno";
    const object = "/org/mpris/MediaPlayer2";
    const player = "org.mpris.MediaPlayer2.Player";
    const properties = "org.freedesktop.DBus.Properties";

    fn open(d: *Desktop) !void {
        const lib = SdBus.load() catch return error.SkipZigTest;
        var buf: [64]u8 = undefined;
        const address = try std.fmt.bufPrintSentinel(&buf, "unix:abstract=zeno-test-{d}", .{std.os.linux.getpid()}, 0);
        var option: [80]u8 = undefined;
        const daemon = std.process.spawn(io, .{
            .argv = &.{ "dbus-daemon", "--session", "--nofork", try std.fmt.bufPrint(&option, "--address={s}", .{address}) },
            .stdout = .ignore,
            .stderr = .ignore,
        }) catch return error.SkipZigTest;
        d.* = .{ .daemon = daemon, .lib = lib, .bus = undefined };
        errdefer d.daemon.kill(io);
        _ = setenv("DBUS_SESSION_BUS_ADDRESS", address, 1);

        var opened: ?*SdBus.Bus = null;
        for (0..500) |_| {
            if (lib.sd_bus_open_user(&opened) >= 0) break;
            try io.sleep(.fromMilliseconds(10), .awake);
        }
        d.bus = opened orelse return error.NoBus;
        try check(lib.sd_bus_match_signal(d.bus, null, zeno, object, properties, "PropertiesChanged", onChanged, d));
        try check(lib.sd_bus_match_signal(d.bus, null, zeno, object, player, "Seeked", onSeeked, d));
    }

    fn close(d: *Desktop) void {
        _ = d.lib.sd_bus_flush_close_unref(d.bus);
        d.daemon.kill(io);
    }

    fn onChanged(_: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const d: *Desktop = @ptrCast(@alignCast(ctx));
        d.changed += 1;
        return 0;
    }

    fn onSeeked(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const d: *Desktop = @ptrCast(@alignCast(ctx));
        var to: i64 = 0;
        if (d.lib.sd_bus_message_read(m, "x", &to) >= 0) d.seeked = to;
        return 0;
    }

    fn message(d: *Desktop, interface: [:0]const u8, member: [:0]const u8) !*SdBus.Message {
        var made: ?*SdBus.Message = null;
        try check(d.lib.sd_bus_message_new_method_call(d.bus, &made, zeno, object, interface, member));
        return made.?;
    }

    fn call(d: *Desktop, m: *SdBus.Message) !*SdBus.Message {
        defer _ = d.lib.sd_bus_message_unref(m);
        var err: SdBus.Error = .{};
        defer d.lib.sd_bus_error_free(&err);
        var reply: ?*SdBus.Message = null;
        try check(d.lib.sd_bus_call(d.bus, m, 5 * std.time.us_per_s, &err, &reply));
        return reply.?;
    }

    fn press(d: *Desktop, member: [:0]const u8) !void {
        _ = d.lib.sd_bus_message_unref(try d.call(try d.message(player, member)));
    }

    /// The reply holds the value, open for reading.
    fn get(d: *Desktop, interface: [:0]const u8, property: [:0]const u8, kind: [:0]const u8) !*SdBus.Message {
        const m = try d.message(properties, "Get");
        try check(d.lib.sd_bus_message_append(m, "ss", interface.ptr, property.ptr));
        const reply = try d.call(m);
        errdefer _ = d.lib.sd_bus_message_unref(reply);
        try check(d.lib.sd_bus_message_enter_container(reply, 'v', kind));
        return reply;
    }

    fn expectText(d: *Desktop, want: []const u8, interface: [:0]const u8, property: [:0]const u8) !void {
        const reply = try d.get(interface, property, "s");
        defer _ = d.lib.sd_bus_message_unref(reply);
        var text: ?[*:0]const u8 = null;
        try check(d.lib.sd_bus_message_read(reply, "s", &text));
        try expectEqualStrings(want, std.mem.span(text.?));
    }

    fn position(d: *Desktop) !f64 {
        const reply = try d.get(player, "Position", "x");
        defer _ = d.lib.sd_bus_message_unref(reply);
        var at: i64 = 0;
        try check(d.lib.sd_bus_message_read(reply, "x", &at));
        return @as(f64, @floatFromInt(at)) / std.time.us_per_s;
    }

    /// Reads what was announced until `done`.
    fn hear(d: *Desktop, comptime done: fn (d: *Desktop) bool) !void {
        for (0..500) |_| {
            while (try SdBus.more(d.lib.sd_bus_process(d.bus, null))) {}
            if (done(d)) return;
            try io.sleep(.fromMilliseconds(10), .awake);
        }
        return error.NeverHeard;
    }
};

const Asked = struct {
    times: std.atomic.Value(u32) = .init(0),

    fn count(a: *Asked) void {
        _ = a.times.fetchAdd(1, .monotonic);
    }
};

test "the desktop sees what plays, and its media keys reach the player" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    var asked: Asked = .{};
    const remote: *Remote = try .start(std.testing.allocator, io, .of(&asked, Asked.count));
    defer remote.end();

    var facts: Remote.Facts = .{ .state = .playing, .file = 7, .title = .init("ፊልም \xff"), .time = 30, .duration = 100, .can_play = true };
    remote.tell(facts);
    // Its name may not be there yet.
    for (0..500) |_| {
        if (d.press("PlayPause")) |_| break else |_| try io.sleep(.fromMilliseconds(10), .awake);
    }
    try expectEqual(.toggle, remote.next().?);

    try d.press("Next");
    try d.press("Previous");
    try d.press("Pause");
    try d.press("Play");
    try d.press("Stop");
    for ([_]Remote.Request{ .next, .previous, .pause, .play, .stop }) |want| try expectEqual(want, remote.next().?);
    try expectEqual(null, remote.next());
    try expectEqual(6, asked.times.load(.monotonic));
    try std.testing.expectError(error.Bus, d.press("OpenUri"));

    try d.expectText("Playing", Desktop.player, "PlaybackStatus");
    try d.expectText("Zeno Player", "org.mpris.MediaPlayer2", "Identity");
    try expectTitle(&d, "ፊልም \u{FFFD}");
    try std.testing.expect(try d.position() >= 30);

    // Paused, the time stands still, and a jump in it is told of.
    try d.hear(struct {
        fn done(x: *Desktop) bool {
            return x.changed == 1;
        }
    }.done);
    facts.state = .paused;
    remote.tell(facts);
    try d.hear(struct {
        fn done(x: *Desktop) bool {
            return x.changed == 2;
        }
    }.done);
    try d.expectText("Paused", Desktop.player, "PlaybackStatus");
    try expectEqual(30, try d.position());
    facts.time = 60;
    remote.tell(facts);
    try d.hear(struct {
        fn done(x: *Desktop) bool {
            return x.seeked == 60 * std.time.us_per_s;
        }
    }.done);
    try expectEqual(2, d.changed);
}

test "the desktop can move in the file, but not past its ends or in one that is gone" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    var asked: Asked = .{};
    const remote: *Remote = try .start(std.testing.allocator, io, .of(&asked, Asked.count));
    defer remote.end();
    remote.tell(.{ .state = .paused, .file = 7, .time = 30, .duration = 100, .can_play = true });
    for (0..500) |_| {
        if (d.position()) |_| break else |_| try io.sleep(.fromMilliseconds(10), .awake);
    }

    for ([_][2]i64{ .{ 10, 40 }, .{ -90, 0 }, .{ 900, 100 } }) |case| {
        const m = try d.message(Desktop.player, "Seek");
        try check(d.lib.sd_bus_message_append(m, "x", case[0] * std.time.us_per_s));
        _ = d.lib.sd_bus_message_unref(try d.call(m));
        try expectEqual(@as(f64, @floatFromInt(case[1])), remote.next().?.go_to);
    }
    for ([_][:0]const u8{ "/org/zeno/file/7", "/org/zeno/file/6" }, [_]?Remote.Request{ .{ .go_to = 50 }, null }) |track, want| {
        const m = try d.message(Desktop.player, "SetPosition");
        try check(d.lib.sd_bus_message_append(m, "ox", track.ptr, @as(i64, 50 * std.time.us_per_s)));
        _ = d.lib.sd_bus_message_unref(try d.call(m));
        try expectEqual(want, remote.next());
    }
}

fn expectTitle(d: *Desktop, want: []const u8) !void {
    const lib = &d.lib;
    const reply = try d.get(Desktop.player, "Metadata", "a{sv}");
    defer _ = lib.sd_bus_message_unref(reply);
    try check(lib.sd_bus_message_enter_container(reply, 'a', "{sv}"));
    while (try SdBus.more(lib.sd_bus_message_enter_container(reply, 'e', "sv"))) {
        var key: ?[*:0]const u8 = null;
        try check(lib.sd_bus_message_read(reply, "s", &key));
        if (std.mem.eql(u8, std.mem.span(key.?), "xesam:title")) {
            var title: ?[*:0]const u8 = null;
            try check(lib.sd_bus_message_read(reply, "v", "s", &title));
            return expectEqualStrings(want, std.mem.span(title.?));
        }
        try check(lib.sd_bus_message_skip(reply, "v"));
        try check(lib.sd_bus_message_exit_container(reply));
    }
    return error.NoTitle;
}
