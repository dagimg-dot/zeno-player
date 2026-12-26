const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");
const system = @import("zeno-system");
const SubtitleSample = @import("SubtitleSample.zig");

/// The file playing, as mpv last told of it, and what can be done with it.
/// For the main thread.
const Player = @This();

pub const Finish = union(enum) {
    ended,
    /// The connection to a link was: `fetchAgain` may bring it back.
    lost,
    gave_up,
    failed: []const u8,
};

pub const Listener = struct {
    ctx: *anyopaque,
    changed: *const fn (ctx: *anyopaque) void,
    finished: *const fn (ctx: *anyopaque, how: Finish) void,
    /// What the link that opened calls itself.
    named: *const fn (ctx: *anyopaque, name: []const u8) void,
    picture_saved: *const fn (ctx: *anyopaque, saved: bool) void,
    subtitles_refused: *const fn (ctx: *anyopaque) void,
};

pub const Lost = struct {
    /// Where it is to go on.
    at: f64,
    tries: u8 = 0,
};

pub const Direction = mpv.Client.Direction;
pub const Precision = mpv.Client.Precision;

pub const Options = struct {
    hwdec: [:0]const u8 = "auto-safe",
    /// Plays into nothing, for tests.
    silent: bool = false,
};

client: mpv.Client,
/// The last one asked for, and the one mpv has got to: until they are the
/// same its news is of a file that is gone.
file: mpv.Client.File = 0,
file_reached: mpv.Client.File = 0,
listener: ?Listener = null,

time: f64 = 0,
duration: f64 = 0,
paused: bool = false,
/// By the person: mpv also pauses, at the end.
held: bool = false,
muted: bool = false,
/// Percent.
/// Only Zeno changes it, so mpv isn't asked: its answers come late.
volume: f64 = 100,
/// Decibels louder than the volume says, for a fade.
gain: f64 = 0,
speed: core.Speed = .usual,
loop: core.Loop = .{},
/// The end was reached and the last picture is held.
ended: bool = false,
open: bool = false,
/// The file is open but nothing of it has been shown or heard yet.
loading: bool = false,
/// It is on the web.
link: bool = false,
/// Its connection was lost, and it stands still.
lost: ?Lost = null,
/// The video track it goes on without.
left_out: ?i64 = null,
/// It was asked for again, and mpv has made none of its pictures yet.
catching_up: bool = false,
/// The file is not to go on without it.
needs_video: bool = false,

tracks_arena: std.heap.ArenaAllocator,
tracks: []const core.Track = &.{},
chapters_arena: std.heap.ArenaAllocator,
chapters: []const core.Chapter = &.{},
/// Counted up with every new list of tracks or chapters.
lists_read: u32 = 0,
tags_arena: std.heap.ArenaAllocator,
tags: mpv.Client.Tags = .{},

subtitle_style: core.SubtitleStyle = .default,
/// The lowest they may go now, in percent down the picture's height.
subtitle_floor: u8 = 100,
subtitle_sample: SubtitleSample = .{},
/// Tenths of a second later than the file says.
subtitle_delay: i32 = 0,
/// To be shown once the file is open, "" for the file's own choice.
subtitle_language: core.settings.Language = .{},
scaled: mpv.scaling.Way = .careful,

pub fn init(gpa: std.mem.Allocator, options: Options) mpv.Client.InitError!Player {
    return .{
        .client = try .initPlayback(.{
            .hwdec = options.hwdec,
            .silent = options.silent,
        }),
        .tracks_arena = .init(gpa),
        .chapters_arena = .init(gpa),
        .tags_arena = .init(gpa),
    };
}

pub fn deinit(p: *Player) void {
    p.client.deinit();
    p.tracks_arena.deinit();
    p.chapters_arena.deinit();
    p.tags_arena.deinit();
}

/// Which mpv plays, copied into `buf`.
pub fn mpvVersion(p: *const Player, buf: []u8) []const u8 {
    return p.client.version(buf);
}

/// `wake` is called on any thread when `drain` is to be called on the main one.
pub fn listen(p: *Player, listener: Listener, wake: core.Callback) void {
    p.listener = listener;
    p.client.listen(wake);
}

pub fn drain(p: *Player) void {
    var changed = false;
    while (p.client.next()) |event| {
        switch (event) {
            .opening => |file| p.file_reached = file,
            .loaded => if (p.isOnFile()) {
                p.preferLanguage();
                p.tags = p.client.tags(p.tags_arena.allocator()) catch .{};
                if (p.link) p.tellName();
                changed = true;
            },
            .arrived => if (p.isOnFile()) {
                p.loading = false;
                changed = true;
            },
            .picture_saved => |saved| if (p.listener) |l| l.picture_saved(l.ctx, saved),
            .subtitles_refused => |file| if (p.open and file == p.file) {
                if (p.listener) |l| l.subtitles_refused(l.ctx);
            },
            else => {
                p.update(event);
                changed = true;
            },
        }
    }
    if (!changed) return;
    p.stirSample();
    if (p.listener) |l| l.changed(l.ctx);
}

fn tellName(p: *Player) void {
    const name = p.client.title();
    if (name.len > 0) if (p.listener) |l| l.named(l.ctx, name.slice());
}

fn isOnFile(p: *const Player) bool {
    return p.file_reached == p.file;
}

fn update(p: *Player, event: mpv.Event) void {
    if (!p.isOnFile()) switch (event) {
        .time, .duration, .ended, .failed => return,
        else => {},
    };
    switch (event) {
        .time => |seconds| if (p.lost) |lost| {
            // mpv tells of the moments it looks for, too, and of the end.
            if (seconds < lost.at + 0.3 or seconds > lost.at + 5) return;
            p.lost = null;
            p.time = seconds;
        } else {
            p.time = seconds;
        },
        .duration => |seconds| p.duration = plausible(seconds),
        .paused => |paused| if (p.lost == null) {
            p.paused = paused;
        },
        .muted => |muted| p.muted = muted,
        .width => |width| {
            p.catching_up = false;
            p.scale(mpv.scaling.wayFor(width));
        },
        .subtitled => |real| {
            p.subtitle_sample.real = real;
            if (!real) p.subtitle_sample.gone = p.time;
        },
        .tracks => |list| {
            p.lists_read +%= 1;
            _ = p.tracks_arena.reset(.retain_capacity);
            p.tracks = list.read(p.tracks_arena.allocator()) catch &.{};
        },
        .chapters => |list| {
            p.lists_read +%= 1;
            _ = p.chapters_arena.reset(.retain_capacity);
            p.chapters = list.read(p.chapters_arena.allocator()) catch &.{};
        },
        // One that still opens can't have ended: the last one had.
        .ended => |ended| if (p.lost != null) {
            // `fetchAgain` looks for itself: it may end again before mpv tells.
        } else if (ended and !p.ended and p.isLost()) {
            p.paused = p.held;
            p.finish(.lost);
        } else if (ended and p.left_out != null and p.time < p.duration - 1) {
            // Only its sound has.
            p.needs_video = true;
        } else if (!(ended and p.loading)) {
            const before = p.ended;
            // Set first: the listener may open the next file.
            p.ended = ended;
            if (ended and !before) p.finish(.ended);
        },
        .failed => |why| if (p.open) {
            p.open = false;
            p.finish(.{ .failed = why });
        },
        .opening, .loaded, .arrived, .picture_saved, .subtitles_refused => unreachable,
    }
}

/// Whether it ended long before its end, and goes on once it is fetched again.
fn isLost(p: *Player) bool {
    if (!p.link or p.loading) return false;
    const least = 5;
    // The news of where it is may come later.
    for ([_]f64{ p.client.time(), p.time }) |at| {
        const left = p.duration - at;
        if (left < least) continue;
        if (!p.client.hasMore(left / p.duration)) return false;
        p.lost = .{ .at = at };
        p.time = at;
        return true;
    }
    return false;
}

/// Counts as a try only when the last one is over.
pub fn fetchAgain(p: *Player) void {
    const lost = if (p.lost) |*lost| lost else return;
    if (!p.client.atEnd()) return;
    lost.tries += 1;
    p.client.fetchAgain(lost.at);
}

/// Until it is played or moved.
pub fn giveUp(p: *Player) void {
    const lost = if (p.lost) |*lost| lost else return;
    lost.tries = 0;
    p.held = true;
    p.paused = true;
    p.finish(.gave_up);
}

fn holdLost(p: *Player, paused: bool) void {
    p.held = paused;
    p.paused = paused;
    // What was asked for may have come by now.
    p.client.setPaused(paused);
    if (!paused) p.finish(.lost);
}

fn moveLost(p: *Player, lost: *Lost, seconds: f64) void {
    lost.* = .{ .at = std.math.clamp(seconds, 0, p.duration) };
    p.time = lost.at;
    p.client.fetchAgain(lost.at);
    if (p.paused) p.client.setPaused(true) else p.finish(.lost);
}

/// A damaged file may claim any length, and times are reckoned from it. What
/// can't be true is as good as none.
fn plausible(length: f64) f64 {
    const longest = 10 * std.time.s_per_day * 365;
    return if (length > 0 and length < longest) length else 0;
}

fn finish(p: *Player, how: Finish) void {
    if (p.listener) |l| l.finished(l.ctx, how);
}

/// mpv's own choice of language won't do: it takes any file beside the video
/// first, whatever its language.
fn preferLanguage(p: *Player) void {
    const code = p.subtitle_language.slice();
    if (code.len == 0) return;
    var arena: std.heap.ArenaAllocator = .init(p.tracks_arena.child_allocator);
    defer arena.deinit();

    const tracks = p.client.tracks(arena.allocator()) catch return;
    if (core.track_list.inLanguage(tracks, .subtitle, code)) |id| p.selectTrack(.subtitle, id);
}

pub const LoadOptions = struct {
    subtitles: []const [:0]const u8 = &.{},
    subtitle_folders: []const [:0]const u8 = &.{},
    strict: bool = false,
    start: f64 = 0,
    /// Codes, or "" for the file's own choice.
    subtitle_language: []const u8 = "",
    audio_language: []const u8 = "",
    subtitles_off: bool = false,
};

pub fn load(p: *Player, path: [:0]const u8, options: LoadOptions) void {
    p.open = true;
    p.loading = true;
    p.time = options.start;
    p.duration = 0;
    p.ended = false;
    p.held = false;
    p.link = core.uri.isLink(path);
    p.lost = null;
    p.left_out = null;
    p.catching_up = false;
    p.needs_video = false;
    p.tags = .{};
    _ = p.tags_arena.reset(.retain_capacity);
    p.subtitle_language = .init(if (options.subtitles_off) "" else options.subtitle_language);
    p.setSubtitleDelay(0);
    p.loop = .{};
    p.client.setLoop(p.loop);

    p.file += 1;
    p.client.open(p.file, path, .{
        .subtitles = options.subtitles,
        .subtitle_folders = options.subtitle_folders,
        .strict = options.strict,
        .start = options.start,
        .audio_language = options.audio_language,
        .subtitles_off = options.subtitles_off,
    });
}

pub fn stop(p: *Player) void {
    p.open = false;
    p.lost = null;
    p.client.stop();
}

pub fn togglePause(p: *Player) void {
    if (p.lost != null) return p.holdLost(!p.paused);
    p.held = !p.paused;
    // At the end there is nothing left to resume: start again.
    if (p.ended) p.client.seekTo(0, .frame);
    p.client.togglePause();
}

pub fn setPaused(p: *Player, paused: bool) void {
    if (p.lost != null) return p.holdLost(paused);
    p.held = paused;
    if (p.ended and !paused) p.client.seekTo(0, .frame);
    p.client.setPaused(paused);
}

pub fn seekTo(p: *Player, seconds: f64, precision: Precision) void {
    if (p.lost) |*lost| return p.moveLost(lost, seconds);
    p.client.seekTo(seconds, precision);
}

pub fn seekBy(p: *Player, seconds: i32) void {
    if (p.lost) |*lost| return p.moveLost(lost, lost.at + @as(f64, @floatFromInt(seconds)));
    p.client.seekBy(seconds);
    // Until mpv says so itself, so several quick ones add up on screen.
    const end = if (p.duration > 0) p.duration else std.math.inf(f64);
    p.time = std.math.clamp(p.time + @as(f64, @floatFromInt(seconds)), 0, end);
}

/// Whether the sound may go on alone for a while.
pub fn canLeaveOutVideo(p: *const Player) bool {
    return p.open and !p.loading and !p.paused and !p.ended and !p.needs_video and p.duration > 0;
}

/// Decoding pictures is nearly all the work of playing a film. `track` is what
/// `mpv.Client.spareVideo` gave.
pub fn leaveOutVideo(p: *Player, track: i64) void {
    p.left_out = track;
    p.client.dropVideo();
}

pub fn bringBackVideo(p: *Player) void {
    p.client.takeVideo(p.left_out orelse return);
    p.left_out = null;
    p.catching_up = true;
    // mpv pauses at what it takes for the end.
    if (p.needs_video) p.client.setPaused(false);
}

/// mpv takes a video back from its next picture on, for which a paused film
/// would wait for ever. This has it show the one there is now, for which the
/// sound waits.
pub fn lookAgain(p: *Player) void {
    p.client.readAgain();
}

pub fn step(p: *Player, direction: Direction) void {
    if (p.lost != null) return;
    // mpv pauses for it.
    p.held = true;
    p.client.step(direction);
}

pub fn savePicture(p: *Player, path: [:0]const u8) void {
    p.client.savePicture(path);
}

pub fn setSpeed(p: *Player, speed: core.Speed) void {
    p.speed = speed;
    p.client.setSpeed(speed);
}

pub fn setAdjustments(p: *Player, adjustments: core.Adjustments) void {
    p.client.setAdjustments(adjustments);
}

pub fn setLoop(p: *Player, loop: core.Loop) void {
    if (std.meta.eql(p.loop, loop)) return;
    // mpv reads ahead, and what it read of a repeat ends where the repeat
    // does: the sound would stop there for good.
    if (p.loop.active() and !loop.active()) p.client.readAgain();
    p.loop = loop;
    p.client.setLoop(loop);
}

/// In percent. Unmutes too: a change is meant to be heard.
pub fn setVolume(p: *Player, percent: f64) void {
    p.volume = std.math.clamp(percent, 0, 100);
    p.client.setVolume(p.volume);
    if (p.muted) p.toggleMute();
}

pub fn setGain(p: *Player, decibels: f64) void {
    if (p.gain == decibels) return;
    p.gain = decibels;
    p.client.setGain(decibels);
}

pub fn toggleMute(p: *Player) void {
    // At once: a second change of the volume must not mute it again.
    p.muted = !p.muted;
    p.client.setMuted(p.muted);
}

pub fn scale(p: *Player, way: mpv.scaling.Way) void {
    if (p.scaled == way) return;
    p.scaled = way;
    p.client.setScaling(way);
}

pub fn selectTrack(p: *Player, kind: core.Track.Kind, id: ?i64) void {
    p.client.selectTrack(kind, id);
}

pub fn addSubtitle(p: *Player, path: [:0]const u8) void {
    p.client.addSubtitle(p.file, path);
}

/// Keeps subtitles above `percent` of the picture's height, as when the
/// controls cover its bottom.
pub fn setSubtitleFloor(p: *Player, percent: u8) void {
    if (p.subtitle_floor == percent) return;
    p.subtitle_floor = percent;
    p.placeSubtitles();
}

pub fn setSubtitleStyle(p: *Player, style: core.SubtitleStyle) void {
    p.client.setSubtitleStyle(style);
    p.subtitle_style = style;
    p.placeSubtitles();
}

fn placeSubtitles(p: *Player) void {
    p.client.setSubtitlePosition(p.subtitlePlace());
    if (p.subtitle_sample.shown) p.client.showSample(p.subtitle_style, p.subtitlePlace());
}

fn subtitlePlace(p: *const Player) u8 {
    return @min(p.subtitle_style.position, p.subtitle_floor);
}

/// Whether a sample shows on the picture while no subtitle does.
pub fn sampleSubtitles(p: *Player, wanted: bool) void {
    p.subtitle_sample.wanted = wanted;
    p.stirSample();
}

fn stirSample(p: *Player) void {
    const due = p.subtitle_sample.due(p.time, p.paused);
    if (due == p.subtitle_sample.shown) return;
    p.subtitle_sample.shown = due;
    if (due) p.client.showSample(p.subtitle_style, p.subtitlePlace()) else p.client.hideSample();
}

pub fn setSubtitleDelay(p: *Player, tenths: i32) void {
    if (p.subtitle_delay == tenths) return;
    p.subtitle_delay = tenths;
    p.client.setSubtitleDelay(p.subtitleDelay());
}

pub fn subtitleDelay(p: *const Player) f64 {
    return @as(f64, @floatFromInt(p.subtitle_delay)) / 10;
}

pub fn trackCount(p: *const Player, kind: core.Track.Kind) usize {
    var n: usize = 0;
    for (p.tracks) |t| n += @intFromBool(t.kind == kind);
    return n;
}
