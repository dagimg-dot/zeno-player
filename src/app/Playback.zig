const std = @import("std");
const core = @import("zeno-core");
const player_layer = @import("zeno-player");
const system = @import("zeno-system");
const Activity = @import("Activity.zig");
const Alone = @import("Alone.zig");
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
/// `lookAfterLost` is to be called.
looking: bool = false,
alone: Alone = .{},

pub fn deinit(p: *Playback) void {
    p.previews.deinit();
    if (p.file) |path| p.gpa.free(path);
}

pub fn open(p: *Playback, path: [:0]const u8, subtitles: []const [:0]const u8) void {
    p.remember();
    if (p.file) |old| p.gpa.free(old);
    p.file = p.gpa.dupeSentinel(u8, path, 0) catch null;
    p.setUpright();
    p.alone = .{ .terms = p.alone.terms };
    p.notices.screen.show(.current);

    const start = p.memory.position(path);
    p.load(path, subtitles, start);
    p.previews.setFile(path);
    p.remembered_at = system.clock.now(p.io);

    var buf: [16]u8 = undefined;
    const title = p.memory.names.of(path);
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

/// Leaves out the pictures of a film nobody sees, and has them back as soon as
/// somebody does. To be called with all news of either.
pub fn attend(p: *Playback) void {
    const alone = &p.alone;
    const player = p.player;
    const unseen = p.notices.screen.unseenFor();
    if (player.left_out != null) {
        const stays = unseen >= alone.terms.patience and !alone.picture_wanted and !player.paused and !player.needs_video;
        if (!stays) p.askPictureBack();
    } else if (alone.back != null) {
        p.awaitPicture();
    } else if (unseen > 0 and player.canLeaveOutVideo()) {
        p.leaveAlone(unseen);
    } else alone.began = null;
}

fn leaveAlone(p: *Playback, unseen: f64) void {
    const now: Alone.Moment = .{ .time = system.clock.now(p.io), .cpu = system.clock.cpu(p.io) };
    const began = p.alone.since(now);
    if (@min(unseen, now.time - began.time) < p.alone.patience()) return;
    // Either may be otherwise later: the work can have been for the playlist's
    // pictures, and a track can be chosen.
    p.alone.began = now;
    if (now.load(began) > p.alone.terms.most_load) return;
    const track = p.player.client.spareVideo() orelse return;

    p.notices.screen.show(.last);
    p.player.leaveOutVideo(track);
}

fn askPictureBack(p: *Playback) void {
    p.notices.screen.show(.next);
    p.player.bringBackVideo();
    p.alone.back = .{ .since = system.clock.now(p.io) };
}

fn awaitPicture(p: *Playback) void {
    const player = p.player;
    const back = &p.alone.back.?;
    const took = system.clock.now(p.io) - back.since;
    const late = took > p.alone.terms.longest_return;
    if (late) player.needs_video = true;
    // mpv is slow to answer while it has much to make.
    if (player.catching_up and !late and !player.paused) return;
    if (player.client.hasPicture()) {
        p.alone.back = null;
        if (took > p.alone.terms.noticed) p.alone.missed = true;
        if (p.alone.picture_wanted) p.savePicture();
        p.alone.picture_wanted = false;
        return;
    }
    if (back.looked or !(late or player.paused)) return;
    back.looked = true;
    player.lookAgain();
}

/// A link whose connection was lost: at once, and then until it plays on.
pub fn fetchAgain(p: *Playback) void {
    const lost = p.player.lost orelse return;
    // Mostly it is back before what was read ahead is played.
    if (lost.tries > 0) p.notices.say("The connection was lost. Trying again.", .{});
    p.player.fetchAgain();
    if (p.looking) return;
    p.looking = true;
    const seconds: u32 = @min(3, lost.tries + 1);
    p.notices.screen.after(seconds * std.time.ms_per_s, .of(p, lookAfterLost));
}

fn lookAfterLost(p: *Playback) void {
    p.looking = false;
    const lost = p.player.lost orelse return;
    // About a minute.
    const most_tries = 20;
    if (p.player.paused) return;
    if (lost.tries >= most_tries) p.player.giveUp() else p.fetchAgain();
}

pub fn seekBy(p: *Playback, seconds: i32) void {
    if (!p.player.open) return;
    p.player.seekBy(seconds);
    p.sayTime(p.player.time, null);
}

pub fn goTo(p: *Playback, seconds: f64) void {
    if (!p.player.open) return;
    p.settle(seconds);
    p.sayTime(p.player.time, null);
}

pub fn drag(p: *Playback, seconds: f64) void {
    p.player.seekTo(seconds, .keyframe);
}

/// As `drag`, for what isn't on the bar: it says how far it went `from` where
/// it began.
pub fn scrub(p: *Playback, from: f64, to: f64) void {
    p.drag(to);
    p.sayTime(to, from);
}

pub fn settle(p: *Playback, seconds: f64) void {
    p.player.seekTo(seconds, .frame);
    // Until mpv says so itself, so that nothing jumps back.
    p.player.time = seconds;
}

fn sayTime(p: *Playback, time: f64, from: ?f64) void {
    p.activity.stir();
    const length = p.player.duration;
    var now: [16]u8 = undefined;
    var total: [16]u8 = undefined;
    var gone: [16]u8 = undefined;
    const at = core.timecode.write(&now, time, length);
    const whole = core.timecode.write(&total, length, length);
    const start = from orelse return p.notices.say("{s} / {s}", .{ at, whole });
    // Between the times as they are written.
    const far = core.timecode.write(&gone, @abs(@floor(time) - @floor(start)), 0);
    p.notices.say("{s} / {s}   {s}{s}", .{ at, whole, if (time < start) "-" else "+", far });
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
    if (p.player.left_out != null) {
        p.alone.picture_wanted = true;
        return p.attend();
    }
    var arena: std.heap.ArenaAllocator = .init(p.gpa);
    defer arena.deinit();
    const a = arena.allocator();

    std.Io.Dir.cwd().createDirPath(p.io, folder) catch |e| return p.notices.warn("Couldn't save the picture", @errorName(e));
    const name = core.media.pictureName(a, p.memory.names.of(path), p.player.time) catch return;
    p.player.savePicture(std.fs.path.joinZ(a, &.{ folder, name }) catch return);
}

pub fn pictureSaved(p: *Playback, saved: bool) void {
    const folder = (p.memory.folders orelse return).pictures;
    if (!saved) return p.notices.warn("Couldn't save the picture", "");
    const parent = std.fs.path.basename(std.fs.path.dirname(folder) orelse "");
    p.notices.say("Saved in {s}/{s}", .{ parent, std.fs.path.basename(folder) });
}
