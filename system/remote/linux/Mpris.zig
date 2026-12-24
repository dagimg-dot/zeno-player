const std = @import("std");
const core = @import("zeno-core");
const SdBus = @import("../../linux/SdBus.zig");
const Remote = @import("../root.zig").Remote;

const check = SdBus.check;
const Facts = Remote.Facts;
const Request = Remote.Request;

/// MPRIS 2.2, the D-Bus interfaces through which Linux desktops, playerctl and
/// headphones control players: https://specifications.freedesktop.org/mpris/latest/
///
/// Left out are LoopStatus and Shuffle: Zeno has neither, and desktops hide
/// their buttons for what a player doesn't name. And Play after Stop goes on
/// from where the file was, as opening it does, not from its start.
const Mpris = @This();

const bus_name = "org.mpris.MediaPlayer2.zeno";
const object = "/org/mpris/MediaPlayer2";
const microseconds = std.time.us_per_s;

const Interface = struct {
    name: [:0]const u8,
    methods: []const Method,
    properties: []const Property,
    signals: []const SdBus.Entry = &.{},

    fn table(comptime i: Interface) []const SdBus.Entry {
        var entries: []const SdBus.Entry = &.{.start};
        for (i.methods) |method| entries = entries ++ .{method.entry()};
        for (i.properties) |property| entries = entries ++ .{property.entry()};
        return entries ++ i.signals ++ [_]SdBus.Entry{.end};
    }
};

const player: Interface = .{
    .name = "org.mpris.MediaPlayer2.Player",
    .methods = &.{ .Next, .Previous, .Pause, .PlayPause, .Stop, .Play, .Seek, .SetPosition, .OpenUri },
    .properties = &.{
        .PlaybackStatus, .Rate,          .Metadata, .Volume,   .Position, .MinimumRate, .MaximumRate,
        .CanGoNext,      .CanGoPrevious, .CanPlay,  .CanPause, .CanSeek,  .CanControl,
    },
    .signals = &.{.signal("Seeked", "x")},
};

const interfaces = [_]Interface{ .{
    .name = "org.mpris.MediaPlayer2",
    .methods = &.{ .Raise, .Quit },
    .properties = &.{ .CanQuit, .Fullscreen, .CanSetFullscreen, .CanRaise, .HasTrackList, .Identity, .DesktopEntry, .SupportedUriSchemes, .SupportedMimeTypes },
}, player };

const Method = enum {
    Raise,
    Quit,
    Next,
    Previous,
    Pause,
    PlayPause,
    Stop,
    Play,
    Seek,
    SetPosition,
    OpenUri,

    fn entry(comptime method: Method) SdBus.Entry {
        return .method(@tagName(method), switch (method) {
            .Seek => "x",
            .SetPosition => "ox",
            .OpenUri => "s",
            else => "",
        }, "", onCall);
    }
};

const Property = enum {
    CanQuit,
    Fullscreen,
    CanSetFullscreen,
    CanRaise,
    HasTrackList,
    Identity,
    DesktopEntry,
    SupportedUriSchemes,
    SupportedMimeTypes,
    PlaybackStatus,
    Rate,
    Metadata,
    Volume,
    Position,
    MinimumRate,
    MaximumRate,
    CanGoNext,
    CanGoPrevious,
    CanPlay,
    CanPause,
    CanSeek,
    CanControl,

    fn entry(comptime property: Property) SdBus.Entry {
        return .property(@tagName(property), switch (property) {
            .Identity, .DesktopEntry, .PlaybackStatus => "s",
            .SupportedUriSchemes, .SupportedMimeTypes => "as",
            .Metadata => "a{sv}",
            .Rate, .Volume, .MinimumRate, .MaximumRate => "d",
            .Position => "x",
            else => "b",
        }, property.news(), onGet, switch (property) {
            .Fullscreen, .Rate, .Volume => onSet,
            else => null,
        });
    }

    fn news(property: Property) SdBus.News {
        return switch (property) {
            // Of the time only jumps are told: listeners count on by themselves.
            .Position, .CanControl => .asked_for,
            .Fullscreen, .PlaybackStatus, .Rate, .Metadata, .Volume, .CanGoNext, .CanGoPrevious, .CanPlay, .CanPause, .CanSeek => .announced,
            else => .never,
        };
    }
};

const Value = union(enum) {
    text: [:0]const u8,
    /// With semicolons between.
    list: []const u8,
    flag: bool,
    number: f64,
    /// Seconds.
    time: f64,
    /// All that is said of the file.
    file: *const Facts,

    fn same(a: Value, b: Value) bool {
        return switch (a) {
            .text => |text| std.mem.eql(u8, text, b.text),
            .list => |list| std.mem.eql(u8, list, b.list),
            .file => |facts| facts.sameFile(b.file),
            inline else => |plain, kind| plain == @field(b, @tagName(kind)),
        };
    }
};

lib: *const SdBus,
bus: *SdBus.Bus,
remote: *Remote,
/// As last announced.
told: Facts = .{},

/// `m` must stay where it is while the bus is used.
pub fn publish(m: *Mpris) !void {
    inline for (interfaces) |interface|
        try check(m.lib.sd_bus_add_object_vtable(m.bus, null, object, interface.name, (comptime interface.table()).ptr, m));
    if (m.lib.sd_bus_request_name(m.bus, bus_name, 0) >= 0) return;
    // Another Zeno has it.
    var buf: [64]u8 = undefined;
    const own = try std.fmt.bufPrintSentinel(&buf, bus_name ++ ".instance{d}", .{std.os.linux.getpid()}, 0);
    try check(m.lib.sd_bus_request_name(m.bus, own, 0));
}

pub fn announce(m: *Mpris, news: Remote.News) !void {
    const facts = m.remote.now();
    if (news.changed) {
        inline for (interfaces) |interface| {
            var names: [interface.properties.len:null]?[*:0]const u8 = @splat(null);
            var n: usize = 0;
            for (interface.properties) |property| {
                if (property.news() != .announced or m.value(property, &facts).same(m.value(property, &m.told))) continue;
                names[n] = @tagName(property);
                n += 1;
            }
            if (n > 0) try check(m.lib.sd_bus_emit_properties_changed_strv(m.bus, object, interface.name, &names));
        }
        m.told = facts;
    }
    if (news.jumped) try check(m.lib.sd_bus_emit_signal(m.bus, object, player.name, "Seeked", "x", toMicroseconds(facts.time)));
}

fn onCall(call: *SdBus.Message, ctx: ?*anyopaque, err: *SdBus.Error) callconv(.c) c_int {
    const m: *Mpris = @ptrCast(@alignCast(ctx));
    m.obey(call) catch |e| return m.refuse(err, e);
    return m.lib.sd_bus_reply_method_return(call, "");
}

fn onGet(_: *SdBus.Bus, _: [*:0]const u8, _: [*:0]const u8, name: [*:0]const u8, reply: *SdBus.Message, ctx: ?*anyopaque, err: *SdBus.Error) callconv(.c) c_int {
    const m: *Mpris = @ptrCast(@alignCast(ctx));
    const facts = m.remote.now();
    // Only names from the tables come here.
    m.append(reply, m.value(std.meta.stringToEnum(Property, std.mem.span(name)).?, &facts)) catch |e| return m.refuse(err, e);
    return 1;
}

fn onSet(_: *SdBus.Bus, _: [*:0]const u8, _: [*:0]const u8, name: [*:0]const u8, wanted: *SdBus.Message, ctx: ?*anyopaque, err: *SdBus.Error) callconv(.c) c_int {
    const m: *Mpris = @ptrCast(@alignCast(ctx));
    m.set(std.meta.stringToEnum(Property, std.mem.span(name)).?, wanted) catch |e| return m.refuse(err, e);
    return 1;
}

const Refusal = error{ Bus, Locked, CannotPlay, NotSupported, BadNumber };

fn refuse(m: *Mpris, err: *SdBus.Error, why: Refusal) c_int {
    const name: [:0]const u8, const message: [:0]const u8 = switch (why) {
        error.Bus => return -@as(c_int, @backingInt(std.os.linux.E.IO)),
        error.Locked => .{ "org.freedesktop.DBus.Error.AccessDenied", "The controls are locked" },
        error.CannotPlay => .{ "org.freedesktop.DBus.Error.Failed", "There is nothing to play" },
        error.NotSupported => .{ "org.freedesktop.DBus.Error.NotSupported", "Zeno can't do that" },
        error.BadNumber => .{ "org.freedesktop.DBus.Error.InvalidArgs", "That number can't be set" },
    };
    return m.lib.sd_bus_error_set(err, name, message);
}

/// While it is locked the app turns down whatever is asked, and shows why.
fn ask(m: *Mpris, request: Request) error{Locked}!void {
    m.remote.ask(request);
    if (m.remote.now().locked) return error.Locked;
}

/// What can't be done now is let be without an error, but for what the
/// standard wants one.
fn obey(m: *Mpris, call: *SdBus.Message) Refusal!void {
    const facts = m.remote.now();
    // Only names from the tables come here.
    switch (std.meta.stringToEnum(Method, std.mem.span(m.lib.sd_bus_message_get_member(call).?)).?) {
        // Wayland lets no app come forward by itself.
        .Raise => return error.NotSupported,
        .Quit => try m.ask(.quit),
        .Next => if (facts.has_next) try m.ask(.next),
        .Previous => if (facts.has_previous) try m.ask(.previous),
        .Pause => if (facts.can_play) try m.ask(.pause),
        .Play => if (facts.can_play) try m.ask(.play),
        .PlayPause => if (facts.can_play) try m.ask(.toggle) else return error.CannotPlay,
        .Stop => try m.ask(.stop),
        .Seek => {
            var by: i64 = 0;
            try check(m.lib.sd_bus_message_read(call, "x", &by));
            const to = facts.time + seconds(by);
            if (facts.duration <= 0) return;
            if (to <= facts.duration) return m.ask(.{ .go_to = @max(0, to) });
            if (facts.has_next) try m.ask(.next);
        },
        .SetPosition => {
            var track: ?[*:0]const u8 = null;
            var at: i64 = 0;
            try check(m.lib.sd_bus_message_read(call, "ox", &track, &at));
            var buf: [32]u8 = undefined;
            // It may be meant for a file that has been left since.
            const meant = std.mem.eql(u8, std.mem.span(track.?), trackPath(&buf, facts.file));
            const to = seconds(at);
            if (meant and facts.duration > 0 and to >= 0 and to <= facts.duration) try m.ask(.{ .go_to = to });
        },
        .OpenUri => {
            var link: ?[*:0]const u8 = null;
            try check(m.lib.sd_bus_message_read(call, "s", &link));
            const gpa = m.remote.gpa;
            const path = (core.uri.filePath(gpa, std.mem.span(link.?)) catch null) orelse return error.NotSupported;
            defer gpa.free(path);
            if (path.len > Facts.Path.longest) return error.NotSupported;
            try m.ask(.{ .open = .init(path) });
        },
    }
}

fn set(m: *Mpris, property: Property, wanted: *SdBus.Message) Refusal!void {
    switch (property) {
        .Fullscreen => {
            var full: c_int = 0;
            try check(m.lib.sd_bus_message_read(wanted, "b", &full));
            try m.ask(.{ .set_full_screen = full != 0 });
        },
        .Volume => try m.ask(.{ .set_volume = std.math.clamp(try m.readNumber(wanted), 0, 1) }),
        .Rate => {
            const rate = try m.readNumber(wanted);
            if (rate < 0) return error.BadNumber;
            // The standard's own way to say it.
            try m.ask(if (rate == 0) .pause else .{ .set_speed = rate });
        },
        else => unreachable,
    }
}

fn readNumber(m: *Mpris, from: *SdBus.Message) error{ Bus, BadNumber }!f64 {
    var number: f64 = 0;
    try check(m.lib.sd_bus_message_read(from, "d", &number));
    return if (std.math.isFinite(number)) number else error.BadNumber;
}

fn value(m: *const Mpris, property: Property, facts: *const Facts) Value {
    return switch (property) {
        .CanQuit, .CanSetFullscreen, .CanControl => .{ .flag = true },
        .CanRaise, .HasTrackList => .{ .flag = false },
        .Fullscreen => .{ .flag = facts.full_screen },
        .Identity => .{ .text = "Zeno Player" },
        .DesktopEntry => .{ .text = "zeno-player" },
        .SupportedUriSchemes => .{ .list = "file" },
        .SupportedMimeTypes => .{ .list = m.remote.media_types },
        .PlaybackStatus => .{ .text = switch (facts.state) {
            .stopped => "Stopped",
            .paused => "Paused",
            .playing => "Playing",
        } },
        .Rate => .{ .number = facts.speed },
        .MinimumRate => .{ .number = core.Speed.slowest.rate() },
        .MaximumRate => .{ .number = core.Speed.fastest.rate() },
        .Metadata => .{ .file = facts },
        .Volume => .{ .number = facts.volume },
        .Position => .{ .time = facts.time },
        .CanGoNext => .{ .flag = facts.has_next },
        .CanGoPrevious => .{ .flag = facts.has_previous },
        .CanPlay, .CanPause => .{ .flag = facts.can_play },
        .CanSeek => .{ .flag = facts.duration > 0 },
    };
}

fn append(m: *Mpris, to: *SdBus.Message, what: Value) error{Bus}!void {
    const lib = m.lib;
    switch (what) {
        .text => |text| try check(lib.sd_bus_message_append(to, "s", text.ptr)),
        .flag => |flag| try check(lib.sd_bus_message_append(to, "b", @as(c_int, @intFromBool(flag)))),
        .number => |number| try check(lib.sd_bus_message_append(to, "d", number)),
        .time => |time| try check(lib.sd_bus_message_append(to, "x", toMicroseconds(time))),
        .file => |facts| try m.appendFile(to, facts),
        .list => |list| {
            try check(lib.sd_bus_message_open_container(to, 'a', "s"));
            var each = std.mem.tokenizeScalar(u8, list, ';');
            while (each.next()) |one| {
                var buf: [128]u8 = undefined;
                const text = std.fmt.bufPrintSentinel(&buf, "{s}", .{one}, 0) catch continue;
                try check(lib.sd_bus_message_append(to, "s", text.ptr));
            }
            try check(lib.sd_bus_message_close_container(to));
        },
    }
}

fn appendFile(m: *Mpris, to: *SdBus.Message, facts: *const Facts) error{Bus}!void {
    const put = m.lib.sd_bus_message_append;
    try check(m.lib.sd_bus_message_open_container(to, 'a', "{sv}"));
    if (facts.state != .stopped) {
        var track: [32]u8 = undefined;
        try check(put(to, "{sv}", "mpris:trackid", "o", trackPath(&track, facts.file).ptr));
        if (facts.duration > 0) try check(put(to, "{sv}", "mpris:length", "x", toMicroseconds(facts.duration)));
        try check(put(to, "{sv}", "xesam:title", "s", facts.title.slice().ptr));
        if (facts.artist.slice().len > 0) try check(put(to, "{sv}", "xesam:artist", "as", @as(c_uint, 1), facts.artist.slice().ptr));
        if (facts.album.slice().len > 0) try check(put(to, "{sv}", "xesam:album", "s", facts.album.slice().ptr));

        // Every byte of a path may take three.
        var link: [3 * Facts.Path.longest + 16]u8 = undefined;
        var w: std.Io.Writer = .fixed(&link);
        core.uri.writeLink(&w, facts.path.slice()) catch unreachable;
        w.writeByte(0) catch unreachable;
        try check(put(to, "{sv}", "xesam:url", "s", w.buffered().ptr));
    }
    try check(m.lib.sd_bus_message_close_container(to));
}

fn trackPath(buf: *[32]u8, file: u32) [:0]const u8 {
    return std.fmt.bufPrintSentinel(buf, "/org/zeno/file/{d}", .{file}, 0) catch unreachable;
}

fn toMicroseconds(time: f64) i64 {
    return std.math.lossyCast(i64, @round(time * microseconds));
}

fn seconds(time: i64) f64 {
    return @as(f64, @floatFromInt(time)) / microseconds;
}
