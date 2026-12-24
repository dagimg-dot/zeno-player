const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const TestBus = @import("../../linux/TestBus.zig");
const Remote = @import("../root.zig").Remote;

const check = SdBus.check;
const io = std.testing.io;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const app = "org.mpris.MediaPlayer2";
const player = "org.mpris.MediaPlayer2.Player";
const second = std.time.us_per_s;

/// A desktop of our own: a bus nothing else is on, Zeno's service, and an app
/// that controls players as playerctl does.
const Desktop = struct {
    private: TestBus,
    lib: SdBus,
    bus: *SdBus.Bus,
    remote: *Remote,
    asked: std.atomic.Value(u32) = .init(0),
    /// The names of what was announced to have changed, each with a space.
    news: std.ArrayList(u8) = .empty,
    seeked: ?i64 = null,
    /// The error the last call was answered with.
    refusal: [64]u8 = @splat(0),

    const zeno = "org.mpris.MediaPlayer2.zeno";
    const object = "/org/mpris/MediaPlayer2";
    const properties = "org.freedesktop.DBus.Properties";
    const gpa = std.testing.allocator;

    fn open(d: *Desktop) !void {
        const private: TestBus = try .start();
        const lib = private.lib;
        d.* = .{ .private = private, .lib = lib, .bus = undefined, .remote = undefined };
        errdefer d.private.stop();
        d.bus = try d.private.connect();
        errdefer _ = lib.sd_bus_flush_close_unref(d.bus);
        try check(lib.sd_bus_match_signal(d.bus, null, zeno, object, properties, "PropertiesChanged", onChanged, d));
        try check(lib.sd_bus_match_signal(d.bus, null, zeno, object, player, "Seeked", onSeeked, d));

        d.remote = try .start(gpa, io, "video/mp4;audio/flac;", .of(d, count));
        errdefer d.remote.end();
        // Its name may not be there yet.
        for (0..500) |_| {
            if (d.expectText("Zeno Player", app, "Identity")) |_| return else |_| try io.sleep(.fromMilliseconds(10), .awake);
        }
        return error.NoZeno;
    }

    fn close(d: *Desktop) void {
        d.remote.end();
        d.news.deinit(gpa);
        _ = d.lib.sd_bus_flush_close_unref(d.bus);
        d.private.stop();
    }

    fn count(d: *Desktop) void {
        _ = d.asked.fetchAdd(1, .monotonic);
    }

    fn onChanged(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const d: *Desktop = @ptrCast(@alignCast(ctx));
        d.readNews(m) catch @panic("news that can't be read");
        return 0;
    }

    fn readNews(d: *Desktop, m: *SdBus.Message) !void {
        try check(d.lib.sd_bus_message_skip(m, "s"));
        try check(d.lib.sd_bus_message_enter_container(m, 'a', "{sv}"));
        while (try SdBus.more(d.lib.sd_bus_message_enter_container(m, 'e', "sv"))) {
            var name: ?[*:0]const u8 = null;
            try check(d.lib.sd_bus_message_read(m, "s", &name));
            try d.news.print(gpa, "{s} ", .{name.?});
            try check(d.lib.sd_bus_message_skip(m, "v"));
            try check(d.lib.sd_bus_message_exit_container(m));
        }
    }

    fn onSeeked(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const d: *Desktop = @ptrCast(@alignCast(ctx));
        var to: i64 = 0;
        if (d.lib.sd_bus_message_read(m, "x", &to) >= 0) d.seeked = to;
        return 0;
    }

    /// Everything Zeno sent before it answers this has been heard after it.
    fn catchUp(d: *Desktop) !void {
        // What its thread took it announces before it answers anything more.
        while (d.hasNews()) try io.sleep(.fromMilliseconds(1), .awake);
        try d.expectText("Zeno Player", app, "Identity");
        while (try SdBus.more(d.lib.sd_bus_process(d.bus, null))) {}
    }

    fn hasNews(d: *Desktop) bool {
        d.remote.monitor.lock();
        defer d.remote.monitor.unlock();
        return d.remote.news.changed or d.remote.news.jumped;
    }

    /// Tells `facts`, and expects just these properties to be announced.
    fn expectNews(d: *Desktop, facts: Remote.Facts, names: []const u8, seeked: ?i64) !void {
        d.news.clearRetainingCapacity();
        d.seeked = null;
        d.remote.tell(facts);
        try d.catchUp();
        try expectEqualStrings(names, d.news.items);
        try expectEqual(seeked, d.seeked);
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
        const result = d.lib.sd_bus_call(d.bus, m, 5 * second, &err, &reply);
        const name = if (err.name) |name| std.mem.span(name) else "";
        d.refusal = @splat(0);
        const short = name[(std.mem.findScalarLast(u8, name, '.') orelse 0)..];
        @memcpy(d.refusal[0..short.len], short);
        try check(result);
        return reply.?;
    }

    fn send(d: *Desktop, m: *SdBus.Message) !void {
        _ = d.lib.sd_bus_message_unref(try d.call(m));
    }

    fn press(d: *Desktop, member: [:0]const u8) !void {
        try d.send(try d.message(player, member));
    }

    fn seek(d: *Desktop, by: i64) !void {
        const m = try d.message(player, "Seek");
        try check(d.lib.sd_bus_message_append(m, "x", by * second));
        try d.send(m);
    }

    fn setPosition(d: *Desktop, track: [:0]const u8, to: i64) !void {
        const m = try d.message(player, "SetPosition");
        try check(d.lib.sd_bus_message_append(m, "ox", track.ptr, to * second));
        try d.send(m);
    }

    fn openLink(d: *Desktop, link: [:0]const u8) !void {
        const m = try d.message(player, "OpenUri");
        try check(d.lib.sd_bus_message_append(m, "s", link.ptr));
        try d.send(m);
    }

    fn set(d: *Desktop, interface: [:0]const u8, property: [:0]const u8, to: union(enum) { number: f64, flag: bool }) !void {
        const m = try d.message(properties, "Set");
        try check(d.lib.sd_bus_message_append(m, "ss", interface.ptr, property.ptr));
        try check(switch (to) {
            .number => |wanted| d.lib.sd_bus_message_append(m, "v", "d", wanted),
            .flag => |flag| d.lib.sd_bus_message_append(m, "v", "b", @as(c_int, @intFromBool(flag))),
        });
        try d.send(m);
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

    fn number(d: *Desktop, property: [:0]const u8) !f64 {
        const reply = try d.get(player, property, "d");
        defer _ = d.lib.sd_bus_message_unref(reply);
        var is: f64 = 0;
        try check(d.lib.sd_bus_message_read(reply, "d", &is));
        return is;
    }

    fn position(d: *Desktop) !f64 {
        const reply = try d.get(player, "Position", "x");
        defer _ = d.lib.sd_bus_message_unref(reply);
        var at: i64 = 0;
        try check(d.lib.sd_bus_message_read(reply, "x", &at));
        return @as(f64, @floatFromInt(at)) / second;
    }

    /// An entry of the metadata, null when there is none.
    fn expectSaid(d: *Desktop, want: ?[]const u8, key: []const u8, kind: [:0]const u8) !void {
        const lib = &d.lib;
        const reply = try d.get(player, "Metadata", "a{sv}");
        defer _ = lib.sd_bus_message_unref(reply);
        try check(lib.sd_bus_message_enter_container(reply, 'a', "{sv}"));
        while (try SdBus.more(lib.sd_bus_message_enter_container(reply, 'e', "sv"))) {
            var name: ?[*:0]const u8 = null;
            try check(lib.sd_bus_message_read(reply, "s", &name));
            if (std.mem.eql(u8, std.mem.span(name.?), key)) {
                var text: ?[*:0]const u8 = null;
                try check(lib.sd_bus_message_enter_container(reply, 'v', kind));
                if (kind[0] == 'a') try check(lib.sd_bus_message_enter_container(reply, 'a', "s"));
                try check(lib.sd_bus_message_read(reply, if (kind[0] == 'o') "o" else "s", &text));
                return expectEqualStrings(want orelse return error.SaidTooMuch, std.mem.span(text.?));
            }
            try check(lib.sd_bus_message_skip(reply, "v"));
            try check(lib.sd_bus_message_exit_container(reply));
        }
        if (want != null) return error.NotSaid;
    }

    fn expectAsked(d: *Desktop, want: ?Remote.Request) !void {
        try expectEqual(want, d.remote.next());
        try expectEqual(null, d.remote.next());
    }

    fn expectRefused(d: *Desktop, name: []const u8, call_result: anyerror!void) !void {
        try std.testing.expectError(error.Bus, call_result);
        try expectEqualStrings(name, std.mem.sliceTo(&d.refusal, 0));
    }
};

const film: Remote.Facts = .{
    .state = .paused,
    .file = 7,
    .title = .init("ፊልም \xff"),
    .path = .init("/v/ፊልም 1.mkv"),
    .time = 30,
    .duration = 100,
    .can_play = true,
    .has_next = true,
};

test "the desktop sees what plays, and its media keys reach the player" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    var facts = film;
    facts.state = .playing;
    facts.has_previous = true;
    d.remote.tell(facts);

    for ([_][:0]const u8{ "PlayPause", "Next", "Previous", "Pause", "Play", "Stop" }) |key| try d.press(key);
    for ([_]Remote.Request{ .toggle, .next, .previous, .pause, .play, .stop }) |want| try expectEqual(want, d.remote.next().?);
    try expectEqual(null, d.remote.next());
    try expectEqual(6, d.asked.load(.monotonic));

    try d.expectText("Playing", player, "PlaybackStatus");
    try expect(try d.position() >= 30);
    try expectEqual(0.2, try d.number("MinimumRate"));
    try expectEqual(4, try d.number("MaximumRate"));
    try d.expectSaid("/org/zeno/file/7", "mpris:trackid", "o");
    try d.expectSaid("ፊልም \u{FFFD}", "xesam:title", "s");
    try d.expectSaid("file:///v/%E1%8D%8A%E1%88%8D%E1%88%9D%201.mkv", "xesam:url", "s");
    try d.expectSaid(null, "xesam:artist", "as");

    facts.artist = .init("Mahmoud Ahmed");
    facts.album = .init("Ere Mela Mela");
    d.remote.tell(facts);
    try d.expectSaid("Mahmoud Ahmed", "xesam:artist", "as");
    try d.expectSaid("Ere Mela Mela", "xesam:album", "s");
}

test "with nothing open the media keys that need a file do nothing" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    try d.expectText("Stopped", player, "PlaybackStatus");
    try d.expectSaid(null, "mpris:trackid", "o");
    for ([_][:0]const u8{ "Next", "Previous", "Pause", "Play" }) |key| try d.press(key);
    try d.seek(10);
    try d.expectAsked(null);
    try d.expectRefused(".Failed", d.press("PlayPause"));
}

test "a length beyond all reason is announced as the longest there is" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    var facts = film;
    facts.duration = 1e297;
    d.remote.tell(facts);
    try d.expectText("Paused", player, "PlaybackStatus");
    facts.state = .playing;
    d.remote.tell(facts);
    try d.expectText("Playing", player, "PlaybackStatus");
}

test "the desktop can move in the file, and past its end to the next" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    d.remote.tell(film);

    for ([_]i64{ 10, -90, 900 }, [_]Remote.Request{ .{ .go_to = 40 }, .{ .go_to = 0 }, .next }) |by, want| {
        try d.seek(by);
        try d.expectAsked(want);
    }
    var last = film;
    last.has_next = false;
    d.remote.tell(last);
    try d.seek(900);
    try d.expectAsked(null);

    try d.setPosition("/org/zeno/file/7", 50);
    try d.expectAsked(.{ .go_to = 50 });
    // Out of the file, or meant for the one before.
    try d.setPosition("/org/zeno/file/7", 101);
    try d.setPosition("/org/zeno/file/7", -1);
    try d.setPosition("/org/zeno/file/6", 50);
    try d.expectAsked(null);
}

test "the desktop can set the volume, the speed and full screen, and nothing else" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    d.remote.tell(film);

    const Case = struct { [:0]const u8, f64, Remote.Request };
    for ([_]Case{
        .{ "Volume", 0.3, .{ .set_volume = 0.3 } },
        .{ "Volume", -2, .{ .set_volume = 0 } },
        .{ "Volume", 7, .{ .set_volume = 1 } },
        .{ "Rate", 1.5, .{ .set_speed = 1.5 } },
        .{ "Rate", 0, .pause },
    }) |case| {
        try d.set(player, case[0], .{ .number = case[1] });
        try d.expectAsked(case[2]);
    }
    try d.set(app, "Fullscreen", .{ .flag = true });
    try d.expectAsked(.{ .set_full_screen = true });

    try d.expectRefused(".InvalidArgs", d.set(player, "Rate", .{ .number = -1 }));
    try d.expectRefused(".InvalidArgs", d.set(player, "Volume", .{ .number = std.math.nan(f64) }));
    try d.expectRefused(".PropertyReadOnly", d.set(player, "CanSeek", .{ .flag = true }));
    try d.expectRefused(".UnknownProperty", d.set(player, "Loudness", .{ .number = 1 }));
    try d.expectAsked(null);
}

test "the desktop can open files by their links, and quit" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    try d.openLink("file:///v/A%20Film.mkv");
    try d.expectAsked(.{ .open = .init("/v/A Film.mkv") });
    try d.expectRefused(".NotSupported", d.openLink("https://example.com/a.mkv"));
    try d.send(try d.message(app, "Quit"));
    try d.expectAsked(.quit);
    try d.expectRefused(".NotSupported", d.send(try d.message(app, "Raise")));
    try d.expectAsked(null);

    // No file has so long a path, and an empty one would clear the playlist.
    var long: [6000:0]u8 = @splat('a');
    @memcpy(long[0..8], "file:///");
    try d.expectRefused(".NotSupported", d.openLink(&long));
    try d.expectAsked(null);

    var facts = film;
    facts.path = .init("https://example.com/film.mkv");
    d.remote.tell(facts);
    try d.expectSaid("https://example.com/film.mkv", "xesam:url", "s");
}

test "while Zeno is locked the desktop hears that nothing was done" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    var facts = film;
    facts.locked = true;
    d.remote.tell(facts);
    try d.expectRefused(".AccessDenied", d.press("PlayPause"));
    // The app is told, to say why.
    try d.expectAsked(.toggle);
    try d.expectRefused(".AccessDenied", d.set(player, "Volume", .{ .number = 1 }));
}

test "only what changed is announced, and of the time only jumps" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    // A file is taken to begin at its start, and this one goes on from 30 s.
    try d.expectNews(film, "PlaybackStatus Metadata CanGoNext CanPlay CanPause CanSeek ", 30 * second);
    try d.expectNews(film, "", null);

    var facts = film;
    facts.time = 30.5;
    try d.expectNews(facts, "", null);
    facts.time = 60;
    try d.expectNews(facts, "", 60 * second);
    try expectEqual(60, try d.position());
    facts.volume = 0.5;
    facts.speed = 2;
    try d.expectNews(facts, "Rate Volume ", null);
    facts.full_screen = true;
    try d.expectNews(facts, "Fullscreen ", null);
    facts.title = .init("Another name");
    try d.expectNews(facts, "Metadata ", null);

    facts.file = 8;
    facts.time = 0;
    try d.expectNews(facts, "Metadata ", null);
    // A picture that stands still though it should move, as on a slow drive.
    facts.state = .playing;
    facts.speed = 1000;
    try d.expectNews(facts, "PlaybackStatus Rate ", null);
    try io.sleep(.fromMilliseconds(20), .awake);
    d.seeked = null;
    d.remote.tell(facts);
    try d.catchUp();
    try expect(d.seeked != null);

    try d.expectNews(.{ .file = 8, .can_play = true }, "Fullscreen PlaybackStatus Rate Metadata Volume CanGoNext CanSeek ", null);
}

test "Zeno describes its interfaces to who asks" {
    var d: Desktop = undefined;
    try d.open();
    defer d.close();
    const reply = try d.call(try d.message("org.freedesktop.DBus.Introspectable", "Introspect"));
    defer _ = d.lib.sd_bus_message_unref(reply);
    var text: ?[*:0]const u8 = null;
    try check(d.lib.sd_bus_message_read(reply, "s", &text));
    const xml = std.mem.span(text.?);
    for ([_][]const u8{
        "<interface name=\"org.mpris.MediaPlayer2\">",
        "<interface name=\"org.mpris.MediaPlayer2.Player\">",
        "<method name=\"SetPosition\">",
        "<signal name=\"Seeked\">",
        "<property name=\"Volume\" type=\"d\" access=\"readwrite\">",
        "<property name=\"Metadata\" type=\"a{sv}\" access=\"read\">",
    }) |part| try expect(std.mem.indexOf(u8, xml, part) != null);
    const position = xml[std.mem.indexOf(u8, xml, "name=\"Position\"").?..];
    try expect(std.mem.indexOf(u8, position[0..std.mem.indexOf(u8, position, "</property>").?], "EmitsChangedSignal\" value=\"false\"") != null);
}
