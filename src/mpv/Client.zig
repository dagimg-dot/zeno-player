const std = @import("std");
const builtin = @import("builtin");
const c = @import("c.zig");
const core = @import("zeno-core");
const Event = @import("event.zig").Event;
const adjustments = @import("options/adjustments.zig");
const lists = @import("lists.zig");
const option = @import("option.zig");
const scaling = @import("options/scaling.zig");
const setup = @import("options/setup.zig");
const subtitle_style = @import("options/subtitle_style.zig");

/// One mpv, spoken to in Zeno's words: nothing outside this module knows
/// mpv's. Commands are sent without waiting for them, from any thread.
const Client = @This();

handle: *c.Handle,

pub const InitError = error{ NoMpv, WrongMpv, BadMpvOption };

pub const Playback = struct {
    hwdec: [:0]const u8 = "auto-safe",
    /// Plays into nothing, for tests.
    silent: bool = false,
};

pub fn initPlayback(o: Playback) InitError!Client {
    keepSignals();
    const client: Client = try .init(&(setup.playback ++ [_]option.Option{
        .{ "hwdec", o.hwdec },
        .{ "ao", if (o.silent) "null" else "" },
    }));
    _ = c.mpv_request_log_messages(client.handle, "warn");
    for (std.enums.values(Property)) |p| _ = c.mpv_observe_property(client.handle, @backingInt(p), p.name(), p.format());
    return client;
}

/// Looking for a way to play sound mpv may start SDL, which takes the signals
/// that end a program for itself, and Zeno would go on.
fn keepSignals() void {
    if (builtin.os.tag != .windows) _ = setenv("SDL_NO_SIGNAL_HANDLERS", "1", 0);
}

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;

/// Whether a video of another shape than what it is drawn into has bars
/// beside it, or is cut to fill it.
pub const Fit = enum { whole, filling };

pub fn initPreviews(fit: Fit) InitError!Client {
    const client: Client = try .init(&(setup.previews ++ [_]option.Option{.{ "panscan", if (fit == .filling) "1" else "0" }}));
    _ = c.mpv_set_option_string(client.handle, setup.previews_ahead[0], setup.previews_ahead[1]);
    return client;
}

fn init(options: []const option.Option) InitError!Client {
    if (c.mpv_client_api_version() >> 16 != c.api_major) return error.WrongMpv;
    const h = c.mpv_create() orelse return error.NoMpv;
    errdefer c.mpv_terminate_destroy(h);

    // An mpv too old for one of these doesn't run it either.
    for (setup.without) |name| _ = c.mpv_set_option_string(h, name, "no");
    for (options) |o| if (c.mpv_set_option_string(h, o[0], o[1]) < 0) return error.BadMpvOption;
    if (c.mpv_initialize(h) < 0) return error.NoMpv;
    return .{ .handle = h };
}

pub fn deinit(client: Client) void {
    c.mpv_set_wakeup_callback(client.handle, null, null);
    c.mpv_terminate_destroy(client.handle);
}

/// `ready` is called on any thread when `next` has something to read. It
/// must not call the client itself.
pub fn listen(client: Client, ready: core.Callback) void {
    c.mpv_set_wakeup_callback(client.handle, ready.call, ready.ctx);
}

const Property = enum(u64) {
    time = 1,
    duration,
    paused,
    muted,
    ended,
    tracks,
    chapters,
    width,
    subtitled,

    fn name(p: Property) [:0]const u8 {
        return switch (p) {
            .time => "time-pos",
            .duration => "duration",
            .paused => "pause",
            .muted => "mute",
            .ended => "eof-reached",
            .tracks => "track-list",
            .chapters => "chapter-list",
            .width => "width",
            // Has a value only while one is shown.
            .subtitled => "sub-start",
        };
    }

    fn format(p: Property) c.Format {
        return switch (p) {
            .time, .duration, .subtitled => .double,
            .paused, .muted, .ended => .flag,
            .tracks, .chapters => .node,
            .width => .int64,
        };
    }
};

/// What a command's answer is known by.
const Reply = packed struct(u64) {
    to: enum(u8) { nothing, opening, picture, subtitles, _ } = .nothing,
    file: File = 0,
};

/// Counted up with each file opened, to tell its news from the last one's.
pub const File = u56;

pub fn next(client: Client) ?Event {
    while (true) {
        const e = c.mpv_wait_event(client.handle, 0);
        switch (e.id) {
            .none => return null,
            .property_change => return changed(@fromBackingInt(e.reply), @ptrCast(@alignCast(e.data.?))) orelse continue,
            .file_loaded => return .loaded,
            .playback_restart => return .arrived,
            .command_reply => {
                const reply: Reply = @bitCast(e.reply);
                switch (reply.to) {
                    .opening => return .{ .opening = reply.file },
                    .picture => return .{ .picture_saved = e.@"error" >= 0 },
                    .subtitles => if (e.@"error" < 0) return .{ .subtitles_refused = reply.file },
                    else => {},
                }
            },
            .end_file => {
                const end: *const c.EndEvent = @ptrCast(@alignCast(e.data.?));
                if (end.reason == .@"error") return .{ .failed = std.mem.span(c.mpv_error_string(end.@"error")) };
            },
            .log_message => {
                const m: *const c.LogEvent = @ptrCast(@alignCast(e.data.?));
                std.log.warn("mpv [{s}] {s}", .{ m.prefix, std.mem.trimEnd(u8, std.mem.span(m.text), "\n") });
            },
            else => {},
        }
    }
}

/// No data means the file that had the property is gone.
fn changed(property: Property, e: *const c.PropertyEvent) ?Event {
    return switch (property) {
        // While a file opens there is none, and it isn't zero.
        .time => .{ .time = read(f64, e.data) orelse return null },
        .duration => .{ .duration = read(f64, e.data) orelse 0 },
        .paused => .{ .paused = (read(c_int, e.data) orelse 0) != 0 },
        .muted => .{ .muted = (read(c_int, e.data) orelse 0) != 0 },
        .ended => .{ .ended = (read(c_int, e.data) orelse 0) != 0 },
        .tracks => .{ .tracks = .{ .node = @ptrCast(@alignCast(e.data)) } },
        .chapters => .{ .chapters = .{ .node = @ptrCast(@alignCast(e.data)) } },
        .width => .{ .width = read(i64, e.data) orelse return null },
        .subtitled => .{ .subtitled = e.data != null },
    };
}

fn read(comptime T: type, data: ?*anyopaque) ?T {
    return @as(*const T, @ptrCast(@alignCast(data orelse return null))).*;
}

pub const Opening = struct {
    /// Shown with the file, besides those mpv finds beside it.
    subtitles: []const [:0]const u8 = &.{},
    /// Beside the file, to look for more in.
    subtitle_folders: []const [:0]const u8 = &.{},
    /// Takes only subtitles named just as the file is, not any that hold its name.
    strict: bool = false,
    start: f64 = 0,
    /// A code, or "" for the file's own choice.
    audio_language: []const u8 = "",
    subtitles_off: bool = false,
};

pub fn open(client: Client, file: File, path: [:0]const u8, o: Opening) void {
    client.setList("sub-files", o.subtitles);
    client.setList("sub-file-paths", o.subtitle_folders);

    // Tracks are chosen anew: mpv would go by the last file's numbers.
    var buf: [160]u8 = undefined;
    const for_file = std.fmt.bufPrintSentinel(&buf, "start={d:.1},sub-auto={s},vid=auto,sid={s},aid=auto,alang={s}", .{
        o.start,
        if (o.strict) "exact" else "fuzzy",
        if (o.subtitles_off) "no" else "auto",
        o.audio_language,
    }, 0) catch "start=0";
    client.commandFor(.{ .to = .opening, .file = file }, &.{ "loadfile", path, "replace", "-1", for_file });
    client.set(.{ "pause", "no" });
}

fn setList(client: Client, name: [:0]const u8, items: []const [:0]const u8) void {
    client.command(&.{ "change-list", name, "clr", "" });
    for (items) |item| client.command(&.{ "change-list", name, "append", item });
}

/// Opens it `percent` of the way in, for a client that shows single pictures.
pub fn openStill(client: Client, file: File, path: [:0]const u8, percent: u8) void {
    var buf: [16]u8 = undefined;
    const start = std.fmt.bufPrintSentinel(&buf, "start={d}%", .{percent}, 0) catch unreachable; // It has the room.
    client.commandFor(.{ .to = .opening, .file = file }, &.{ "loadfile", path, "replace", "-1", start });
}

pub fn stop(client: Client) void {
    client.command(&.{"stop"});
}

pub fn togglePause(client: Client) void {
    client.command(&.{ "cycle", "pause" });
}

pub fn setPaused(client: Client, paused: bool) void {
    client.command(&.{ "set", "pause", if (paused) "yes" else "no" });
}

pub fn setMuted(client: Client, muted: bool) void {
    client.command(&.{ "set", "mute", if (muted) "yes" else "no" });
}

/// Keyframes come at once; the very frame takes a moment.
pub const Precision = enum { frame, keyframe };

pub fn seekTo(client: Client, seconds: f64, precision: Precision) void {
    client.print(&.{"seek"}, "{d:.3}", .{seconds}, &.{switch (precision) {
        .frame => "absolute+exact",
        .keyframe => "absolute+keyframes",
    }});
}

/// Where it is, 0 when it is nowhere.
pub fn time(client: Client) f64 {
    var seconds: f64 = 0;
    _ = c.mpv_get_property(client.handle, Property.time.name(), .double, &seconds);
    return seconds;
}

/// Whether it stands at the end, or at what mpv takes for it.
pub fn atEnd(client: Client) bool {
    var ended: c_int = 0;
    _ = c.mpv_get_property(client.handle, Property.ended.name(), .flag, &ended);
    return ended != 0;
}

/// Whether more of a file that ended can be asked for, as when the connection
/// was lost. `left` is how much of its time is missing, of 1. A length may be
/// a wrong guess, but then nearly all of the file was read.
pub fn hasMore(client: Client, left: f64) bool {
    var buf: [4]u8 = undefined;
    if (!std.mem.eql(u8, client.text("seekable", &buf), "yes")) return false;
    if (std.mem.eql(u8, client.text("partially-seekable", &buf), "yes")) return false;
    const size: f64 = @floatFromInt(client.int("stream-end"));
    const at: f64 = @floatFromInt(client.int("stream-pos"));
    return size <= 0 or at <= 0 or 1 - at / size > left / 10;
}

/// Asks for the file again from `seconds` on, with nothing kept of what was
/// read, which mpv would only play to its end once more.
pub fn fetchAgain(client: Client, seconds: f64) void {
    client.command(&.{"drop-buffers"});
    client.seekTo(seconds, .frame);
    client.setPaused(false);
}

pub fn seekBy(client: Client, seconds: i32) void {
    client.print(&.{"seek"}, "{d}", .{seconds}, &.{"relative"});
}

/// Drops what was read ahead and goes on from the same moment.
pub fn readAgain(client: Client) void {
    client.command(&.{ "seek", "0", "relative+exact" });
}

pub const Direction = enum { forward, back };

pub fn step(client: Client, direction: Direction) void {
    client.command(&.{switch (direction) {
        .forward => "frame-step",
        .back => "frame-back-step",
    }});
}

pub fn savePicture(client: Client, path: [:0]const u8) void {
    client.commandFor(.{ .to = .picture }, &.{ "screenshot-to-file", path, "subtitles" });
}

pub fn setVolume(client: Client, percent: f64) void {
    client.setTo("volume", "{d:.2}", .{percent});
}

/// Decibels on top of the volume, which stays what it is.
pub fn setGain(client: Client, decibels: f64) void {
    client.setTo("volume-gain", "{d:.1}", .{decibels});
}

/// The sound keeps its pitch.
pub fn setSpeed(client: Client, speed: core.Speed) void {
    client.setTo("speed", "{f}", .{speed});
}

pub fn setLoop(client: Client, loop: core.Loop) void {
    if (loop.from) |from| client.setTo("ab-loop-a", "{d:.3}", .{from}) else client.set(.{ "ab-loop-a", "no" });
    if (loop.to) |to| client.setTo("ab-loop-b", "{d:.3}", .{to}) else client.set(.{ "ab-loop-b", "no" });
}

pub fn setAdjustments(client: Client, a: core.Adjustments) void {
    var buf: adjustments.Buffers = undefined;
    for (adjustments.options(a, &buf)) |o| client.set(o);
}

pub fn setScaling(client: Client, way: scaling.Way) void {
    for (scaling.options(way)) |o| client.set(o);
}

pub fn selectTrack(client: Client, kind: core.Track.Kind, id: ?i64) void {
    const name = switch (kind) {
        .audio => "aid",
        .subtitle => "sid",
    };
    if (id) |n| client.setTo(name, "{d}", .{n}) else client.set(.{ name, "no" });
}

/// The number of the video track, if the file can go on without it and have
/// it back soon: it has sound, more than one picture, and the processor makes
/// them. Over a network going back for them would take long.
pub fn spareVideo(client: Client) ?i64 {
    const facts = [_]struct { [:0]const u8, []const u8 }{
        .{ "current-tracks/video/image", "no" },
        .{ "current-tracks/audio/selected", "yes" },
        .{ "hwdec-current", "no" },
        .{ "seekable", "yes" },
        .{ "partially-seekable", "no" },
        .{ "demuxer-via-network", "no" },
    };
    var buf: [64]u8 = undefined;
    for (facts) |fact| if (!std.mem.eql(u8, client.text(fact[0], &buf), fact[1])) return null;

    // It comes back with its next picture, and a talk's next slide may be far.
    if (client.int("estimated-vf-fps") < 10) return null;
    // In others, as MPEG-TS, mpv waits for the next keyframe instead.
    const format = client.text("file-format", &buf);
    for ([_][]const u8{ "mkv", "mp4", "avi" }) |kind| {
        if (std.mem.indexOf(u8, format, kind) != null) return client.int("current-tracks/video/id");
    }
    return null;
}

/// Makes no pictures until `takeVideo`. Waits until the last one is gone, so
/// that none comes late.
pub fn dropVideo(client: Client) void {
    var args = [_:null]?[*:0]const u8{ "set", "vid", "no" };
    _ = c.mpv_command(client.handle, &args);
}

pub fn takeVideo(client: Client, id: i64) void {
    client.setTo("vid", "{d}", .{id});
}

/// Whether there is a picture to save.
pub fn hasPicture(client: Client) bool {
    var node: c.Node = undefined;
    if (c.mpv_get_property(client.handle, "video-frame-info", .node, &node) < 0) return false;
    c.mpv_free_node_contents(&node);
    return true;
}

/// To `file`, which is the one open.
pub fn addSubtitle(client: Client, file: File, path: [:0]const u8) void {
    client.commandFor(.{ .to = .subtitles, .file = file }, &.{ "sub-add", path, "select" });
}

/// All but the position, which has its own.
pub fn setSubtitleStyle(client: Client, style: core.SubtitleStyle) void {
    var buf: subtitle_style.Buffers = undefined;
    for (subtitle_style.options(style, &buf)) |o| client.set(o);
}

/// Percent down the picture's height.
pub fn setSubtitlePosition(client: Client, percent: u8) void {
    client.setTo("sub-pos", "{d}", .{percent});
}

/// Draws a line over the picture just as a subtitle of that look would be,
/// `percent` down its height, or changes the one there.
pub fn showSample(client: Client, style: core.SubtitleStyle, percent: u8) void {
    var buf: subtitle_style.Buffers = undefined;
    for (subtitle_style.sampleOptions(style, percent, &buf)) |o| client.set(o);
    client.command(&.{ "osd-overlay", sample_id, "ass-events", "Sample subtitle", "0", subtitle_style.lines });
}

pub fn hideSample(client: Client) void {
    client.command(&.{ "osd-overlay", sample_id, "none", "" });
}

const sample_id = "1";

pub fn setSubtitleDelay(client: Client, seconds: f64) void {
    client.setTo("sub-delay", "{d:.1}", .{seconds});
}

/// Asked for now, when the news of them may still be on its way.
pub fn tracks(client: Client, a: std.mem.Allocator) error{OutOfMemory}![]const core.Track {
    var node: c.Node = undefined;
    if (c.mpv_get_property(client.handle, Property.tracks.name(), .node, &node) < 0) return &.{};
    defer c.mpv_free_node_contents(&node);
    return (lists.Tracks{ .node = &node }).read(a);
}

/// What a file says of itself, "" where it says nothing.
pub const Tags = struct {
    title: []const u8 = "",
    artist: []const u8 = "",
    album: []const u8 = "",
};

pub fn tags(client: Client, a: std.mem.Allocator) error{OutOfMemory}!Tags {
    var found: Tags = .{};
    inline for (@typeInfo(Tags).@"struct".field_names) |name| {
        if (c.mpv_get_property_string(client.handle, "metadata/by-key/" ++ name)) |own| {
            defer c.mpv_free(own);
            @field(found, name) = try a.dupe(u8, std.mem.span(own));
        }
    }
    return found;
}

/// What the open file or the page it is on calls itself, "" when neither does.
pub fn title(client: Client) core.LinkNames.Name {
    var said: [1024]u8 = undefined;
    var written: [1024]u8 = undefined;
    const it = client.text("media-title", &said);
    // What mpv says instead.
    return .init(if (std.mem.eql(u8, it, client.text("filename", &written))) "" else it);
}

/// As mpv words it, copied into `buf`.
pub fn version(client: Client, buf: []u8) []const u8 {
    return client.text("mpv-version", buf);
}

/// The size the video is meant to be seen at, or zeros before there is one.
pub fn displaySize(client: Client) [2]i64 {
    return .{ client.int("dwidth"), client.int("dheight") };
}

/// A property by mpv's own name, 0 when it has none. For measuring and tests.
pub fn int(client: Client, name: [:0]const u8) i64 {
    var value: i64 = 0;
    _ = c.mpv_get_property(client.handle, name, .int64, &value);
    return value;
}

/// A property as mpv words it, copied into `buf`; "" when it has none. For
/// measuring and tests.
pub fn text(client: Client, name: [:0]const u8, buf: []u8) []const u8 {
    const own = c.mpv_get_property_string(client.handle, name) orelse return "";
    defer c.mpv_free(own);
    const whole = std.mem.span(own);
    const n = @min(whole.len, buf.len);
    @memcpy(buf[0..n], whole[0..n]);
    return buf[0..n];
}

fn set(client: Client, o: option.Option) void {
    client.command(&.{ "set", o[0], o[1] });
}

fn setTo(client: Client, name: [:0]const u8, comptime fmt: []const u8, args: anytype) void {
    client.print(&.{ "set", name }, fmt, args, &.{});
}

/// A command with one word formatted, between those `before` and `after` it.
fn print(client: Client, before: []const [:0]const u8, comptime fmt: []const u8, args: anytype, after: []const [:0]const u8) void {
    var buf: [40]u8 = undefined;
    const word = std.fmt.bufPrintSentinel(&buf, fmt, args, 0) catch return;
    var words: [most_words][:0]const u8 = undefined;
    @memcpy(words[0..before.len], before);
    words[before.len] = word;
    const rest = words[before.len + 1 ..][0..after.len];
    @memcpy(rest, after);
    client.command(words[0 .. before.len + 1 + after.len]);
}

const most_words = 6;

fn command(client: Client, args: []const [:0]const u8) void {
    client.commandFor(.{}, args);
}

/// mpv copies `args`; the answer comes back as `reply`.
fn commandFor(client: Client, reply: Reply, args: []const [:0]const u8) void {
    var list: [most_words:null]?[*:0]const u8 = @splat(null);
    for (args, list[0..args.len]) |arg, *slot| slot.* = arg.ptr;
    _ = c.mpv_command_async(client.handle, @bitCast(reply), &list);
}

test "Zeno can be told to end while SDL plays its sound" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    _ = setenv("SDL_AUDIODRIVER", "dummy", 1);
    const client: Client = try .initPlayback(.{});
    defer client.deinit();
    client.set(.{ "ao", "sdl" });
    client.open(1, "src/tests/fixtures/song.mp3", .{});
    var buf: [8]u8 = undefined;
    const plays = for (0..500) |_| {
        if (std.mem.eql(u8, client.text("current-ao", &buf), "sdl")) break true;
        try std.testing.io.sleep(.fromMilliseconds(10), .awake);
    } else false;
    // An mpv made without it.
    if (!plays) return error.SkipZigTest;
    var now: std.posix.Sigaction = undefined;
    std.posix.sigaction(.TERM, null, &now);
    try std.testing.expectEqual(std.posix.SIG.DFL, now.handler.handler);
}

test "a client starts, takes commands and tells of them" {
    const client: Client = try .initPlayback(.{ .silent = true });
    defer client.deinit();
    client.setMuted(true);
    for (0..400) |_| {
        while (client.next()) |e| if (e == .muted and e.muted) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NoNews;
}
