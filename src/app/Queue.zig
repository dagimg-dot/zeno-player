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
/// Milliseconds. Most of what is opened is found before it.
const patience = 600;

/// What was opened, and is still looked through.
const Opening = struct {
    search: *system.Search.Running,
    how: How,
    /// `files_opened` when it was.
    file: u32,
    /// Something of it is in the playlist.
    found: bool = false,
    played: bool = false,
};

gpa: std.mem.Allocator,
/// For threads that outlive the app: a drive that is gone never lets them go.
lasting: std.mem.Allocator = std.heap.smp_allocator,
io: std.Io,
notices: *Notices,
memory: *Memory,
tracks: *Tracks,
playback: *Playback,
opened: core.Callback,
/// Run when the last file was over before it was known to be the last.
over: core.Callback,
/// Run on any thread when there is something to `take`. Null until the app
/// listens: then, as in most tests, all is found on opening.
found: ?core.Callback = null,
/// The earliest first.
openings: std.ArrayList(Opening) = .empty,
/// For more to be found: nothing follows the file that is over.
waiting: enum { no, after_end, after_failure } = .no,
playlist: core.Playlist,
thumbnails: Thumbnails,
/// To be taken out before the next frame.
removing: ?usize = null,
/// What is copied is to be opened before the next frame.
opening_copied: bool = false,
failures: u8 = 0,
files_opened: u32 = 0,

pub fn deinit(q: *Queue) void {
    for (q.openings.items) |opening| opening.search.drop();
    q.openings.deinit(q.gpa);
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
///
/// A drive that takes longer than a moment holds nothing up: the first file
/// plays as soon as it is found, and the rest follows it into the playlist.
pub fn open(q: *Queue, paths: []const []const u8, how: How) void {
    q.look(paths, how) catch return q.notices.warn("Not enough memory to open that", "");
    q.take();
}

fn look(q: *Queue, paths: []const []const u8, how: How) error{OutOfMemory}!void {
    try q.openings.ensureUnusedCapacity(q.gpa, 1);
    // Added files are chosen one by one: their folder stays out of it.
    const search = try system.Search.start(q.lasting, q.io, paths, how == .replace, q.found);
    q.openings.appendAssumeCapacity(.{ .search = search, .how = how, .file = q.files_opened });
    search.waitFor(system.errand.moment);
    if (!search.hasEnded()) q.notices.screen.after(patience, .of(q, tellOfOpening));
}

/// Whether nothing was found yet of something that was opened.
pub fn isOpening(q: *const Queue) bool {
    return q.unfound() != null;
}

fn unfound(q: *const Queue) ?Opening {
    return for (q.openings.items) |opening| {
        if (!opening.found) break opening;
    } else null;
}

/// Once it has taken more than a moment.
pub fn tellOfOpening(q: *Queue) void {
    const opening = q.unfound() orelse return;
    const paths = opening.search.task.paths;
    if (paths.len > 0) q.notices.say("Opening {s}…", .{q.memory.names.of(paths[0])});
}

/// On the main thread: what was found since the last time.
pub fn take(q: *Queue) void {
    var i: usize = 0;
    while (i < q.openings.items.len) {
        const how = q.openings.items[i].how;
        // What is added comes after all that was opened before it.
        if (how == .add and i > 0) {
            i += 1;
            continue;
        }
        const search = q.openings.items[i].search;
        const found = system.Search.take(search);
        const any = found.files.len > 0 or (found.end != null and found.end.?.only != null);
        // Not before: subtitles dropped in the meantime are no reason to stop.
        if (how == .replace and any) while (i > 0) : (i -= 1) q.openings.orderedRemove(0).search.drop();

        q.receive(&q.openings.items[i], found) catch q.notices.warn("Not enough memory to open that", "");
        if (found.end == null) {
            i += 1;
            continue;
        }
        _ = q.openings.orderedRemove(i);
        search.drop();
    }

    if (q.openings.items.len > 0) return;
    const was_last = q.isWaiting();
    q.waiting = .no;
    if (was_last) q.over.run();
}

fn receive(q: *Queue, opening: *Opening, found: system.Search.Found) error{OutOfMemory}!void {
    const had_some = opening.found;
    if (found.end) |end| for (end.names) |it| {
        _ = try q.memory.names.learn(it.link, it.name);
    };
    if (found.files.len > 0) try q.put(opening, found.files, 0, &.{});
    const end = found.end orelse return;
    if (end.out_of_memory) return error.OutOfMemory;
    if (end.only) |folder| return q.put(opening, folder.files, folder.index, end.subtitles);
    if (!opening.found) {
        if (end.subtitles.len == 0) return q.notices.warn("Nothing to play in that", "");
        if (opening.file != q.files_opened) return q.notices.warn("The subtitles weren't added", "Another file began to play in the meantime.");
        return q.tracks.addSubtitles(end.subtitles);
    }
    if (!opening.played) return;
    // Those beside a video it finds by itself.
    if (end.astray) q.notices.warn("Some subtitles weren't added", "To add one from another folder, open it with its video alone, or drop it while that plays.");
    // When it began to play, only a part of it was there to be saved.
    if (had_some) q.memory.saveSession(&q.playlist);
}

/// The first of what was opened plays, unless it is added to something playing.
fn put(q: *Queue, opening: *Opening, files: []const []const u8, first: usize, subtitles: []const []const u8) error{OutOfMemory}!void {
    const begins = !opening.found;
    if (begins and opening.how == .replace) {
        q.playlist.clear();
        q.removing = null;
    }
    const at = q.playlist.paths.items.len;
    try q.playlist.append(files);
    for (files) |path| try q.memory.names.read(path);
    opening.found = true;
    q.notices.screen.redraw();

    if (begins) q.failures = 0;
    if (!begins or (opening.how == .add and q.playback.player.open)) {
        if (q.isWaiting()) q.next();
        return;
    }
    var arena: std.heap.ArenaAllocator = .init(q.gpa);
    defer arena.deinit();
    const own = try arena.allocator().alloc([:0]const u8, subtitles.len);
    for (subtitles, own) |path, *copy| copy.* = try arena.allocator().dupeSentinel(u8, path, 0);
    opening.played = true;
    q.playWith(at + first, own);
}

pub fn openLinks(q: *Queue, links: []const []const u8, how: How) void {
    var arena: std.heap.ArenaAllocator = .init(q.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var paths: std.ArrayList([]const u8) = .empty;
    for (links) |link| {
        const path = core.uri.filePath(a, link) catch return;
        paths.append(a, path orelse if (core.uri.isRemote(link)) link else continue) catch return;
    }
    q.open(paths.items, how);
}

/// Plays the links in the text copied last, once the frame that draws the
/// names it frees is done with them.
pub fn openCopied(q: *Queue) void {
    q.opening_copied = true;
    q.notices.screen.redraw();
}

fn openCopiedNow(q: *Queue) void {
    const text = q.notices.screen.copied(q.gpa) orelse "";
    defer q.gpa.free(text);
    var links: std.ArrayList([]const u8) = .empty;
    defer links.deinit(q.gpa);
    var words = std.mem.tokenizeAny(u8, text, &std.ascii.whitespace);
    while (words.next()) |word| if (core.uri.isRemote(word) or std.mem.startsWith(u8, word, "file://")) links.append(q.gpa, word) catch return;
    if (links.items.len == 0) return q.notices.say("No link is copied", .{});
    q.openLinks(links.items, .replace);
}

pub fn play(q: *Queue, i: usize) void {
    q.playWith(i, &.{});
}

fn playWith(q: *Queue, i: usize, subtitles: []const [:0]const u8) void {
    q.waiting = .no;
    q.playlist.current = i;
    q.files_opened +%= 1;
    q.playback.open(q.playlist.paths.items[i], subtitles);
    q.memory.saveSession(&q.playlist);
    q.opened.run();
}

pub fn next(q: *Queue) void {
    if (q.playlist.next()) |i| q.play(i);
}

/// After a file that is over, or can't be played: with the next, or with what
/// is found next.
pub fn goOn(q: *Queue) void {
    if (q.playlist.next()) |i| return q.play(i);
    if (q.openings.items.len > 0) q.waiting = if (q.playback.player.open) .after_end else .after_failure;
}

/// Whoever went back in the file, or stopped it, waits no more.
fn isWaiting(q: *const Queue) bool {
    const player = q.playback.player;
    return switch (q.waiting) {
        .no => false,
        .after_end => player.open and player.ended,
        .after_failure => !player.open,
    };
}

/// Whether nothing follows the current file, nor may yet be found.
pub fn isAtLast(q: *const Queue) bool {
    return q.playlist.next() == null and q.openings.items.len == 0;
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
    var buf: [300]u8 = undefined;
    var more: [300]u8 = undefined;
    // mpv finds the video on a page with it, and says no more than that it failed.
    const is_page = core.uri.isRemote(path) and core.media.fileIn(path) == null and q.playback.player.loading;
    const reason = if (is_page) std.fmt.bufPrint(&more, "Videos on pages like YouTube's need yt-dlp, up to date. mpv says: {s}.", .{why}) catch why else why;
    q.notices.warn(std.fmt.bufPrint(&buf, "Couldn't play {s}", .{q.memory.names.of(path)}) catch "Couldn't play the file", reason);
    q.failures +|= 1;
    if (q.failures < most_failures) q.goOn();
}

/// Takes a file out once the frame that draws its name is done with it. One
/// that is playing plays on.
pub fn remove(q: *Queue, i: usize) void {
    q.removing = i;
    q.notices.screen.redraw();
}

/// To be called before anything is drawn: what was asked for in the last frame.
pub fn beforeFrame(q: *Queue) void {
    if (q.opening_copied) {
        q.opening_copied = false;
        q.openCopiedNow();
    }
    q.finishRemoving();
}

fn finishRemoving(q: *Queue) void {
    const i = q.removing orelse return;
    q.removing = null;
    if (i >= q.playlist.paths.items.len) return;
    q.playlist.remove(i);
    // Now: an empty one isn't saved on quitting, where there may never have
    // been any.
    q.memory.saveSession(&q.playlist);
}

pub fn title(q: *const Queue) []const u8 {
    return q.memory.names.of(q.playlist.currentPath() orelse return "");
}

/// What the link that plays calls itself. A link to a file has its name, as
/// files have. False when that changes nothing.
pub fn named(q: *Queue, name: []const u8) bool {
    const link = q.playlist.currentPath() orelse return false;
    if (core.media.fileIn(link) != null) return false;
    if (!(q.memory.names.learn(link, name) catch false)) return false;
    q.memory.saveSession(&q.playlist);
    return true;
}

pub fn save(q: *Queue, path: []const u8) void {
    system.media_files.savePlaylist(q.io, q.gpa, path, q.playlist.paths.items, &q.memory.names) catch |e|
        q.notices.warn("Couldn't save the playlist", @errorName(e));
}

pub fn restore(q: *Queue) void {
    var arena: std.heap.ArenaAllocator = .init(q.gpa);
    defer arena.deinit();
    const last = q.memory.session(arena.allocator());
    q.playlist.append(last.paths) catch return;
    // Without the memory for a name, the link is there to be read.
    for (last.names) |it| _ = q.memory.names.learn(it.link, it.name) catch {};
    for (last.paths) |path| q.memory.names.read(path) catch {};
    q.playlist.current = last.current;
}
