const std = @import("std");
const SdBus = @import("../../linux/SdBus.zig");
const Remote = @import("../root.zig").Remote;

const check = SdBus.check;
const Facts = Remote.Facts;

/// MPRIS, the D-Bus interface through which Linux desktops, playerctl and
/// headphones control players: https://specifications.freedesktop.org/mpris/latest/
const Mpris = @This();

const name = "org.mpris.MediaPlayer2.zeno";
const object = "/org/mpris/MediaPlayer2";
const app_interface = "org.mpris.MediaPlayer2";
const player_interface = "org.mpris.MediaPlayer2.Player";
const properties_interface = "org.freedesktop.DBus.Properties";
const microseconds = std.time.us_per_s;

const AppProperty = enum { CanQuit, CanRaise, HasTrackList, Identity, DesktopEntry, SupportedUriSchemes, SupportedMimeTypes };
const PlayerProperty = enum {
    PlaybackStatus,
    Metadata,
    Rate,
    Volume,
    CanGoNext,
    CanGoPrevious,
    CanPlay,
    CanPause,
    CanSeek,
    CanControl,
    MinimumRate,
    MaximumRate,
    Position,

    /// The time is asked for, not announced.
    const announced = std.enums.values(PlayerProperty)[0..9];
};
const Method = enum { Next, Previous, Play, Pause, PlayPause, Stop, Seek, SetPosition };

lib: *const SdBus,
bus: *SdBus.Bus,
remote: *Remote,

/// `m` must stay where it is while the bus is used.
pub fn publish(m: *Mpris) !void {
    try check(m.lib.sd_bus_add_object(m.bus, null, object, onCall, m));
    if (m.lib.sd_bus_request_name(m.bus, name, 0) >= 0) return;
    // Another Zeno has it.
    var buf: [64]u8 = undefined;
    const own = try std.fmt.bufPrintSentinel(&buf, name ++ ".instance{d}", .{std.os.linux.getpid()}, 0);
    try check(m.lib.sd_bus_request_name(m.bus, own, 0));
}

pub fn announce(m: *Mpris, news: Remote.News) !void {
    if (!news.changed and !news.jumped) return;
    const facts = m.remote.now();
    if (news.changed) {
        const signal = try m.newSignal(properties_interface, "PropertiesChanged");
        defer _ = m.lib.sd_bus_message_unref(signal);
        try check(m.lib.sd_bus_message_append(signal, "s", player_interface));
        try m.appendTable(signal, PlayerProperty, PlayerProperty.announced, &facts);
        try check(m.lib.sd_bus_message_append(signal, "as", @as(c_uint, 0)));
        try check(m.lib.sd_bus_send(m.bus, signal, null));
    }
    if (news.jumped) {
        const signal = try m.newSignal(player_interface, "Seeked");
        defer _ = m.lib.sd_bus_message_unref(signal);
        try check(m.lib.sd_bus_message_append(signal, "x", toMicroseconds(facts.time)));
        try check(m.lib.sd_bus_send(m.bus, signal, null));
    }
}

fn newSignal(m: *Mpris, interface: [:0]const u8, member: [:0]const u8) !*SdBus.Message {
    var made: ?*SdBus.Message = null;
    try check(m.lib.sd_bus_message_new_signal(m.bus, &made, object, interface, member));
    return made.?;
}

/// 1 when the call was answered; after 0 the library says that there is no
/// such thing here.
fn onCall(call: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
    const m: *Mpris = @ptrCast(@alignCast(ctx));
    m.answer(call) catch |e| switch (e) {
        error.Unknown => return 0,
        error.Bus => return -@as(c_int, @backingInt(std.os.linux.E.IO)),
    };
    return 1;
}

fn answer(m: *Mpris, call: *SdBus.Message) error{ Unknown, Bus }!void {
    const interface = std.mem.span(m.lib.sd_bus_message_get_interface(call) orelse return error.Unknown);
    const member = std.mem.span(m.lib.sd_bus_message_get_member(call) orelse return error.Unknown);
    var made: ?*SdBus.Message = null;
    try check(m.lib.sd_bus_message_new_method_return(call, &made));
    const reply = made.?;
    defer _ = m.lib.sd_bus_message_unref(reply);

    if (std.mem.eql(u8, interface, player_interface)) {
        try m.obey(call, std.meta.stringToEnum(Method, member) orelse return error.Unknown);
    } else if (std.mem.eql(u8, interface, properties_interface)) {
        try m.read(call, member, reply);
    } else return error.Unknown;
    try check(m.lib.sd_bus_send(m.bus, reply, null));
}

fn obey(m: *Mpris, call: *SdBus.Message, method: Method) !void {
    m.remote.ask(switch (method) {
        .Next => .next,
        .Previous => .previous,
        .Play => .play,
        .Pause => .pause,
        .PlayPause => .toggle,
        .Stop => .stop,
        .Seek => seek: {
            var by: i64 = 0;
            try check(m.lib.sd_bus_message_read(call, "x", &by));
            break :seek m.goTo(m.remote.now().time + seconds(by)) orelse return;
        },
        .SetPosition => position: {
            var track: ?[*:0]const u8 = null;
            var to: i64 = 0;
            try check(m.lib.sd_bus_message_read(call, "ox", &track, &to));
            // Meant for a file that has been left since.
            var buf: [32]u8 = undefined;
            if (!std.mem.eql(u8, std.mem.span(track.?), trackPath(&buf, m.remote.now().file))) return;
            break :position m.goTo(seconds(to)) orelse return;
        },
    });
}

fn goTo(m: *Mpris, to: f64) ?Remote.Request {
    const duration = m.remote.now().duration;
    return if (duration > 0) .{ .go_to = std.math.clamp(to, 0, duration) } else null;
}

fn read(m: *Mpris, call: *SdBus.Message, member: []const u8, reply: *SdBus.Message) !void {
    const facts = m.remote.now();
    var interface: ?[*:0]const u8 = null;
    if (std.mem.eql(u8, member, "GetAll")) {
        try check(m.lib.sd_bus_message_read(call, "s", &interface));
        const of = std.mem.span(interface.?);
        if (std.mem.eql(u8, of, app_interface)) return m.appendTable(reply, AppProperty, std.enums.values(AppProperty), &facts);
        if (std.mem.eql(u8, of, player_interface)) return m.appendTable(reply, PlayerProperty, std.enums.values(PlayerProperty), &facts);
    } else if (std.mem.eql(u8, member, "Get")) {
        var property: ?[*:0]const u8 = null;
        try check(m.lib.sd_bus_message_read(call, "ss", &interface, &property));
        const of = std.mem.span(interface.?);
        const wanted = std.mem.span(property.?);
        if (std.mem.eql(u8, of, app_interface)) if (std.meta.stringToEnum(AppProperty, wanted)) |p| return m.append(reply, p, &facts);
        if (std.mem.eql(u8, of, player_interface)) if (std.meta.stringToEnum(PlayerProperty, wanted)) |p| return m.append(reply, p, &facts);
    }
    return error.Unknown;
}

fn appendTable(m: *Mpris, to: *SdBus.Message, comptime Property: type, properties: []const Property, facts: *const Facts) error{Bus}!void {
    const lib = m.lib;
    try check(lib.sd_bus_message_open_container(to, 'a', "{sv}"));
    for (properties) |property| {
        try check(lib.sd_bus_message_open_container(to, 'e', "sv"));
        try check(lib.sd_bus_message_append(to, "s", @tagName(property).ptr));
        try m.append(to, property, facts);
        try check(lib.sd_bus_message_close_container(to));
    }
    try check(lib.sd_bus_message_close_container(to));
}

/// The property's value, as a variant.
fn append(m: *Mpris, to: *SdBus.Message, property: anytype, facts: *const Facts) error{Bus}!void {
    const put = m.lib.sd_bus_message_append;
    try check(switch (@TypeOf(property)) {
        AppProperty => switch (property) {
            .CanQuit, .CanRaise, .HasTrackList => put(to, "v", "b", @as(c_int, 0)),
            .Identity => put(to, "v", "s", "Zeno Player"),
            .DesktopEntry => put(to, "v", "s", "zeno-player"),
            .SupportedUriSchemes, .SupportedMimeTypes => put(to, "v", "as", @as(c_uint, 0)),
        },
        PlayerProperty => switch (property) {
            .PlaybackStatus => put(to, "v", "s", @as([*:0]const u8, switch (facts.state) {
                .stopped => "Stopped",
                .paused => "Paused",
                .playing => "Playing",
            })),
            .Metadata => return m.appendMetadata(to, facts),
            .Rate => put(to, "v", "d", facts.speed),
            .MinimumRate => put(to, "v", "d", @min(1, facts.speed)),
            .MaximumRate => put(to, "v", "d", @max(1, facts.speed)),
            .Volume => put(to, "v", "d", facts.volume),
            .Position => put(to, "v", "x", toMicroseconds(facts.time)),
            .CanGoNext => put(to, "v", "b", @as(c_int, @intFromBool(facts.has_next))),
            .CanGoPrevious => put(to, "v", "b", @as(c_int, @intFromBool(facts.has_previous))),
            .CanPlay, .CanPause => put(to, "v", "b", @as(c_int, @intFromBool(facts.can_play))),
            .CanSeek => put(to, "v", "b", @as(c_int, @intFromBool(facts.duration > 0))),
            .CanControl => put(to, "v", "b", @as(c_int, 1)),
        },
        else => comptime unreachable,
    });
}

fn appendMetadata(m: *Mpris, to: *SdBus.Message, facts: *const Facts) error{Bus}!void {
    const lib = m.lib;
    try check(lib.sd_bus_message_open_container(to, 'v', "a{sv}"));
    try check(lib.sd_bus_message_open_container(to, 'a', "{sv}"));
    if (facts.state != .stopped) {
        var buf: [32]u8 = undefined;
        try check(lib.sd_bus_message_append(to, "{sv}", "mpris:trackid", "o", trackPath(&buf, facts.file).ptr));
        try check(lib.sd_bus_message_append(to, "{sv}", "xesam:title", "s", facts.title.slice().ptr));
        if (facts.duration > 0) try check(lib.sd_bus_message_append(to, "{sv}", "mpris:length", "x", toMicroseconds(facts.duration)));
    }
    try check(lib.sd_bus_message_close_container(to));
    try check(lib.sd_bus_message_close_container(to));
}

fn trackPath(buf: *[32]u8, file: u32) [:0]const u8 {
    return std.fmt.bufPrintSentinel(buf, "/org/zeno/file/{d}", .{file}, 0) catch unreachable;
}

fn toMicroseconds(time: f64) i64 {
    return @intFromFloat(@round(time * microseconds));
}

fn seconds(time: i64) f64 {
    return @as(f64, @floatFromInt(time)) / microseconds;
}
