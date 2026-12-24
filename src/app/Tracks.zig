const std = @import("std");
const core = @import("zeno-core");
const Memory = @import("Memory.zig");
const Notices = @import("Notices.zig");
const Player = @import("zeno-player").Player;

const Kind = core.Track.Kind;

const Tracks = @This();

gpa: std.mem.Allocator,
player: *Player,
notices: *Notices,
memory: *Memory,
/// The languages at the top of the menus: those picked before this file was
/// opened, so that picking another doesn't move the rows.
leading: std.enums.EnumArray(Kind, core.settings.Language) = .initFill(.{}),
/// Subtitles were turned off, until some are picked.
subtitles_off: bool = false,

pub fn renew(t: *Tracks) void {
    for (std.enums.values(Kind)) |kind| t.leading.set(kind, t.wanted(kind).*);
}

fn wanted(t: *Tracks, kind: Kind) *core.settings.Language {
    return switch (kind) {
        .subtitle => &t.memory.settings.subtitle_language,
        .audio => &t.memory.settings.audio_language,
    };
}

pub fn rows(t: *const Tracks, a: std.mem.Allocator, kind: Kind) error{OutOfMemory}![]const core.track_list.Row {
    return core.track_list.arrange(a, t.player.tracks, kind, t.leading.get(kind).slice());
}

pub fn select(t: *Tracks, kind: Kind, id: ?i64) void {
    t.player.selectTrack(kind, id);
    if (kind == .subtitle) t.subtitles_off = id == null;

    const track = for (t.player.tracks) |track| {
        if (track.kind == kind and track.id == id) break track;
    } else return;
    const language = t.wanted(kind);
    if (!core.language.isCode(track.lang) or std.mem.eql(u8, language.slice(), track.lang)) return;
    language.set(track.lang);
    t.memory.saveSettings();
}

pub fn cycle(t: *Tracks, kind: Kind) void {
    var arena: std.heap.ArenaAllocator = .init(t.gpa);
    defer arena.deinit();
    const list = t.rows(arena.allocator(), kind) catch return;
    const label = switch (kind) {
        .subtitle => "Subtitles",
        .audio => "Audio",
    };

    const following = for (list, 1..) |row, i| {
        if (row.selected) break i;
    } else 0;
    if (list.len == 0) return t.notices.say("{s} off", .{label});
    if (kind == .subtitle and following == list.len) {
        t.select(kind, null);
        return t.notices.say("{s} off", .{label});
    }

    const row = list[following % list.len];
    t.select(kind, row.id);
    const alike = for (list) |other| {
        if (other.id != row.id and std.mem.eql(u8, other.name, row.name)) break true;
    } else false;
    if (alike) t.notices.say("{s}: {s}, {s}", .{ label, row.name, row.detail }) else t.notices.say("{s}: {s}", .{ label, row.name });
}

pub fn addSubtitles(t: *Tracks, paths: []const []const u8) void {
    if (!t.player.open) return t.notices.warn("Play a video first, then add its subtitles", "");
    t.subtitles_off = false;
    for (paths) |path| {
        const copy = t.gpa.dupeSentinel(u8, path, 0) catch return t.notices.warn("Not enough memory to add that", "");
        defer t.gpa.free(copy);
        t.player.addSubtitle(copy);
    }
}

pub fn setStyle(t: *Tracks, style: core.SubtitleStyle) void {
    // Saved on quitting, like the volume: a drag changes it many times.
    t.memory.settings.subtitles = style;
    t.player.setSubtitleStyle(style);
}

pub fn delaySubtitles(t: *Tracks, tenths: i32) void {
    if (!t.player.open) return;
    t.player.setSubtitleDelay(t.player.subtitle_delay + tenths);
    t.notices.say("Subtitle delay {d:.1} s", .{t.player.subtitleDelay()});
}
