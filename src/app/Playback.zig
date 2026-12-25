const std = @import("std");
const core = @import("zeno-core");
const player_layer = @import("zeno-player");
const system = @import("zeno-system");
const Activity = @import("Activity.zig");
const Memory = @import("Memory.zig");
const Notices = @import("Notices.zig");
const Tracks = @import("Tracks.zig");

const Player = player_layer.Player;
const Previews = player_layer.Previews;

const Playback = @This();

/// Seconds between saves of the position while playing.
const remember_every = 30;

gpa: std.mem.Allocator,
io: std.Io,
player: *Player,
notices: *Notices,
memory: *Memory,
tracks: *Tracks,
activity: *Activity,
previews: Previews,
/// The file mpv has, which the playlist may have lost by now.
file: ?[:0]u8 = null,
adjustments: core.Adjustments = .default,
remembered_at: f64 = 0,
was_paused: bool = false,

pub fn deinit(p: *Playback) void {
    p.previews.deinit();
    if (p.file) |path| p.gpa.free(path);
}

pub fn open(p: *Playback, path: [:0]const u8, subtitles: []const [:0]const u8) void {
    p.remember();
    if (p.file) |old| p.gpa.free(old);
    p.file = p.gpa.dupeSentinel(u8, path, 0) catch null;
    p.setUpright();

    const start = p.memory.position(path);
    p.load(path, subtitles, start);
    p.previews.setFile(path);
    p.remembered_at = system.clock.now(p.io);

    var buf: [16]u8 = undefined;
    const title = core.media.title(path);
    if (start > 0) p.notices.say("{s}, from {s}", .{ title, core.timecode.write(&buf, start, 0) }) else p.notices.say("{s}", .{title});
}

fn load(p: *Playback, path: [:0]const u8, subtitles: []const [:0]const u8, start: f64) void {
    var arena: std.heap.ArenaAllocator = .init(p.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const beside = system.subtitles.beside(p.io, a, path) catch system.subtitles.Beside{};
    // Without the memory to add those mpv would miss, it plays with the rest.
    const all = std.mem.concat(a, [:0]const u8, &.{ subtitles, beside.missed }) catch subtitles;

    // Subtitles opened with the video are what is wanted, whatever their language.
    const given = subtitles.len > 0;
    if (given) p.tracks.subtitles_off = false;
    p.tracks.renew();
    const settings = &p.memory.settings;
    p.player.load(path, .{
        .subtitles = all,
        .subtitle_folders = beside.folders,
        .strict = beside.crowded,
        .start = start,
        .subtitle_language = if (given) "" else settings.subtitle_language.slice(),
        .audio_language = settings.audio_language.slice(),
        .subtitles_off = p.tracks.subtitles_off,
    });
}

/// Leaves the file where it is, to be gone on with from the start screen.
pub fn stop(p: *Playback) void {
    if (!p.player.open) return;
    p.remember();
    p.player.stop();
    p.notices.screen.redraw();
}

/// A turn is for one file: the next need not have been filmed on its side.
fn setUpright(p: *Playback) void {
    if (p.adjustments.turn == .none) return;
    var upright = p.adjustments;
    upright.turn = .none;
    p.setAdjustments(upright);
}

pub fn remember(p: *Playback) void {
    const path = p.file orelse return;
    const player = p.player;
    if (!player.open or player.duration <= 0) return;
    p.remembered_at = system.clock.now(p.io);
    const keep = core.Positions.worthKeeping(core.media.kindOf(path), player.time, player.duration);
    p.memory.setPosition(path, if (keep) player.time else null);
}

/// On pausing, and now and then, in case Zeno is never closed properly.
pub fn rememberSometimes(p: *Playback) void {
    const paused = p.player.paused;
    if ((paused and !p.was_paused) or system.clock.now(p.io) - p.remembered_at > remember_every) p.remember();
    p.was_paused = paused;
}

pub fn seekBy(p: *Playback, seconds: i32) void {
    if (!p.player.open) return;
    p.player.seekBy(seconds);
    p.sayTime();
}

pub fn goTo(p: *Playback, seconds: f64) void {
    if (!p.player.open) return;
    p.settle(seconds);
    p.sayTime();
}

pub fn drag(p: *Playback, seconds: f64) void {
    p.player.seekTo(seconds, .keyframe);
}

/// As `drag`, for what isn't on the bar: it says how far it went `from` where
/// it began.
pub fn scrub(p: *Playback, from: f64, to: f64) void {
    p.drag(to);
    const length = p.player.duration;
    var now: [16]u8 = undefined;
    var total: [16]u8 = undefined;
    var gone: [16]u8 = undefined;
    p.notices.say("{s} / {s}   {s}{s}", .{
        core.timecode.write(&now, to, length),
        core.timecode.write(&total, length, length),
        if (to < from) "-" else "+",
        // Between the times as they are written.
        core.timecode.write(&gone, @abs(@floor(to) - @floor(from)), 0),
    });
    p.activity.stir();
}

pub fn settle(p: *Playback, seconds: f64) void {
    p.player.seekTo(seconds, .frame);
    // Until mpv says so itself, so that nothing jumps back.
    p.player.time = seconds;
}

fn sayTime(p: *Playback) void {
    const length = p.player.duration;
    var now: [16]u8 = undefined;
    var total: [16]u8 = undefined;
    p.notices.say("{s} / {s}", .{ core.timecode.write(&now, p.player.time, length), core.timecode.write(&total, length, length) });
    p.activity.stir();
}

pub fn step(p: *Playback, direction: Player.Direction) void {
    if (p.player.open) p.player.step(direction);
}

pub fn setSpeed(p: *Playback, speed: core.Speed) void {
    p.player.setSpeed(speed);
    p.notices.say("Speed {f}x", .{speed});
}

pub fn setVolume(p: *Playback, percent: f64) void {
    p.player.setVolume(percent);
    const settings = &p.memory.settings;
    settings.volume = @intFromFloat(@round(p.player.volume));
    p.notices.say("Volume {d}%", .{settings.volume});
    p.activity.stir();
}

pub fn toggleMute(p: *Playback) void {
    // mpv's answer comes later; this is what it will be.
    if (p.player.muted) p.notices.say("Volume {d:.0}%", .{p.player.volume}) else p.notices.say("Muted", .{});
    p.player.toggleMute();
}

pub fn nextChapter(p: *Playback) void {
    p.goToChapter(core.Chapter.next(p.player.chapters, p.player.time), "Last chapter");
}

pub fn previousChapter(p: *Playback) void {
    p.goToChapter(core.Chapter.previous(p.player.chapters, p.player.time), "No chapter before this");
}

fn goToChapter(p: *Playback, index: ?usize, none: []const u8) void {
    if (!p.player.open) return;
    const chapters = p.player.chapters;
    const i = index orelse return p.notices.say("{s}", .{if (chapters.len == 0) "No chapters" else none});
    p.goTo(chapters[i].time);
    if (chapters[i].title.len > 0) p.notices.say("{s}", .{chapters[i].title}) else p.notices.say("Chapter {d}", .{i + 1});
}

pub fn beginLoop(p: *Playback) void {
    if (p.player.open) p.setLoop(p.player.loop.begin(p.player.time));
}

pub fn endLoop(p: *Playback) void {
    if (p.player.open) p.setLoop(p.player.loop.end(p.player.time));
}

pub fn clearLoop(p: *Playback) void {
    if (p.player.loop.from != null) p.setLoop(.{});
}

fn setLoop(p: *Playback, loop: core.Loop) void {
    p.player.setLoop(loop);
    const length = p.player.duration;
    var from_buf: [16]u8 = undefined;
    var to_buf: [16]u8 = undefined;
    const from = core.timecode.write(&from_buf, loop.from orelse return p.notices.say("Repeat off", .{}), length);
    const to = core.timecode.write(&to_buf, loop.to orelse return p.notices.say("Repeat from {s}", .{from}), length);
    p.notices.say("Repeat {s} to {s}", .{ from, to });
}

pub fn setAdjustments(p: *Playback, adjustments: core.Adjustments) void {
    p.adjustments = adjustments;
    p.player.setAdjustments(adjustments);
}

pub fn savePicture(p: *Playback) void {
    const folder = (p.memory.folders orelse return).pictures;
    const path = p.file orelse return;
    if (!p.player.open) return;
    var arena: std.heap.ArenaAllocator = .init(p.gpa);
    defer arena.deinit();
    const a = arena.allocator();

    std.Io.Dir.cwd().createDirPath(p.io, folder) catch |e| return p.notices.warn("Couldn't save the picture", @errorName(e));
    const name = core.media.pictureName(a, path, p.player.time) catch return;
    p.player.savePicture(std.fs.path.joinZ(a, &.{ folder, name }) catch return);
}

pub fn pictureSaved(p: *Playback, saved: bool) void {
    const folder = (p.memory.folders orelse return).pictures;
    if (!saved) return p.notices.warn("Couldn't save the picture", "");
    const parent = std.fs.path.basename(std.fs.path.dirname(folder) orelse "");
    p.notices.say("Saved in {s}/{s}", .{ parent, std.fs.path.basename(folder) });
}
