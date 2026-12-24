const std = @import("std");
const core = @import("zeno-core");
const system = @import("zeno-system");
const Thumbnails = @import("zeno-player").Thumbnails;
const Memory = @import("Memory.zig");
const Notices = @import("Notices.zig");
const Playback = @import("Playback.zig");
const Tracks = @import("Tracks.zig");

const Queue = @This();

/// So many files in a row that can't be played, and no more are tried: a
/// drive that is gone takes all its files with it.
const most_failures = 3;

gpa: std.mem.Allocator,
io: std.Io,
notices: *Notices,
memory: *Memory,
tracks: *Tracks,
playback: *Playback,
opened: core.Callback,
playlist: core.Playlist,
thumbnails: Thumbnails,
/// To be taken out before the next frame.
removing: ?usize = null,
failures: u8 = 0,
files_opened: u32 = 0,

pub fn deinit(q: *Queue) void {
    q.thumbnails.deinit();
    q.playlist.deinit();
}

pub const How = enum {
    replace,
    add,
};

/// Opens files, folders and playlists. A single file opened brings the rest
/// of its folder, and starts there. Subtitles among them go to the video
/// opened with them, or, dropped alone, to the one playing.
pub fn open(q: *Queue, paths: []const []const u8, how: How) void {
    var arena: std.heap.ArenaAllocator = .init(q.gpa);
    defer arena.deinit();
    q.openIn(arena.allocator(), paths, how) catch q.notices.warn("Not enough memory to open that", "");
}

fn openIn(q: *Queue, a: std.mem.Allocator, paths: []const []const u8, how: How) error{OutOfMemory}!void {
    const found = try system.media_files.find(q.io, a, paths);
    if (found.media.len == 0) {
        if (found.subtitles.len == 0) return q.notices.warn("Nothing to play in that", "");
        return q.tracks.addSubtitles(found.subtitles);
    }

    if (how == .replace) q.playlist.clear();
    q.failures = 0;
    // Added files are chosen one by one: their folder stays out of it.
    const folder = if (how == .replace) q.folderOf(a, paths, found.media) else null;
    const first = q.playlist.paths.items.len + if (folder) |f| f.index else 0;
    try q.playlist.append(if (folder) |f| f.files else found.media);
    if (how == .add and q.playback.player.open) return q.notices.screen.redraw();

    if (found.media.len > 1) {
        q.play(first);
        // Those beside a video it finds by itself.
        for (found.subtitles) |path| if (!isBesideOne(path, found.media))
            return q.notices.warn("Some subtitles weren't added", "To add one from another folder, open it with its video alone, or drop it while that plays.");
        return;
    }
    const subtitles = try a.alloc([:0]const u8, found.subtitles.len);
    for (found.subtitles, subtitles) |path, *copy| copy.* = try a.dupeSentinel(u8, path, 0);
    q.playWith(first, subtitles);
}

fn isBesideOne(path: []const u8, media: []const []const u8) bool {
    const folder = std.fs.path.dirname(path) orelse "";
    for (media) |one| if (std.mem.eql(u8, folder, std.fs.path.dirname(one) orelse "")) return true;
    return false;
}

/// The folder of the one file opened; null when there are more, or when it
/// came out of a folder or a playlist rather than being named itself.
fn folderOf(q: *Queue, a: std.mem.Allocator, paths: []const []const u8, media: []const []const u8) ?system.media_files.Folder {
    if (media.len != 1) return null;
    for (paths) |path| {
        // Without its folder the file still plays.
        if (std.mem.eql(u8, path, media[0])) return system.media_files.folderOf(q.io, a, path) catch null;
    }
    return null;
}

pub fn openLinks(q: *Queue, links: []const []const u8, how: How) void {
    var arena: std.heap.ArenaAllocator = .init(q.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var paths: std.ArrayList([]const u8) = .empty;
    for (links) |link| {
        const path = core.uri.filePath(a, link) catch return;
        paths.append(a, path orelse continue) catch return;
    }
    q.open(paths.items, how);
}

pub fn play(q: *Queue, i: usize) void {
    q.playWith(i, &.{});
}

fn playWith(q: *Queue, i: usize, subtitles: []const [:0]const u8) void {
    q.playlist.current = i;
    q.files_opened +%= 1;
    q.playback.open(q.playlist.paths.items[i], subtitles);
    q.memory.saveSession(&q.playlist);
    q.opened.run();
}

pub fn next(q: *Queue) void {
    if (q.playlist.next()) |i| q.play(i);
}

pub fn previous(q: *Queue) void {
    if (q.playlist.previous()) |i| q.play(i);
}

/// The next or previous file as the desktop asks for it: what is paused stays
/// so, unless the end paused it.
pub fn skip(q: *Queue, to: ?usize) void {
    const player = q.playback.player;
    const paused = player.paused and !player.ended;
    q.play(to orelse return);
    if (paused) player.setPaused(true);
}

pub fn canPlay(q: *const Queue) bool {
    return q.playback.player.open or q.playlist.current != null or q.playlist.next() != null;
}

pub fn togglePause(q: *Queue) void {
    if (q.playback.player.open) return q.playback.player.togglePause();
    // The last playlist may say where to go on.
    if (q.playlist.current) |i| q.play(i) else q.next();
}

pub fn setPaused(q: *Queue, paused: bool) void {
    if (q.playback.player.open) q.playback.player.setPaused(paused) else if (!paused) q.togglePause();
}

pub fn failed(q: *Queue, why: []const u8) void {
    const path = q.playlist.currentPath() orelse return;
    var buf: [256]u8 = undefined;
    q.notices.warn(std.fmt.bufPrint(&buf, "Couldn't play {s}", .{core.media.title(path)}) catch "Couldn't play the file", why);
    q.failures +|= 1;
    if (q.failures < most_failures) q.next();
}

/// Takes a file out once the frame that draws its name is done with it. One
/// that is playing plays on.
pub fn remove(q: *Queue, i: usize) void {
    q.removing = i;
    q.notices.screen.redraw();
}

pub fn finishRemoving(q: *Queue) void {
    const i = q.removing orelse return;
    q.removing = null;
    if (i >= q.playlist.paths.items.len) return;
    q.playlist.remove(i);
    // Now: an empty one isn't saved on quitting, where there may never have
    // been any.
    q.memory.saveSession(&q.playlist);
}

pub fn title(q: *const Queue) []const u8 {
    return core.media.title(q.playlist.currentPath() orelse return "");
}

pub fn save(q: *Queue, path: []const u8) void {
    system.media_files.savePlaylist(q.io, q.gpa, path, q.playlist.paths.items) catch |e|
        q.notices.warn("Couldn't save the playlist", @errorName(e));
}

pub fn restore(q: *Queue) void {
    var arena: std.heap.ArenaAllocator = .init(q.gpa);
    defer arena.deinit();
    const last = q.memory.session(arena.allocator());
    q.playlist.append(last.paths) catch return;
    q.playlist.current = last.current;
}
