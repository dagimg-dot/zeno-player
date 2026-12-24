const std = @import("std");
const core = @import("zeno-core");
const replace = @import("replace.zig");

const Kind = core.media.Kind;

/// Enough for any library, and an end to a drop of a whole disk.
const max_files = 20_000;
/// Of any kind: folders full of other things are given up on in a second or so.
const max_entries = 200_000;

pub const Found = struct {
    media: []const []const u8 = &.{},
    subtitles: []const []const u8 = &.{},
};

/// Files sort by name; a playlist keeps its own order.
pub fn find(io: std.Io, a: std.mem.Allocator, paths: []const []const u8) error{OutOfMemory}!Found {
    var finder: Finder = .{ .io = io, .a = a };
    for (paths) |path| try finder.add(path);
    return finder.finish();
}

/// So that it means the same file wherever Zeno is started from.
pub fn absolute(io: std.Io, a: std.mem.Allocator, path: []const u8) error{OutOfMemory}![]const u8 {
    if (try core.uri.filePath(a, path)) |file| return file;
    if (std.fs.path.isAbsolute(path) or core.uri.isLink(path)) return path;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const n = std.process.currentPath(io, &buf) catch return path;
    return std.fs.path.resolve(a, &.{ buf[0..n], path });
}

pub const Folder = struct {
    files: []const []const u8,
    index: usize,
};

/// Videos beside a video, music beside music, and nothing from folders inside it.
pub fn folderOf(io: std.Io, a: std.mem.Allocator, path: []const u8) error{OutOfMemory}!?Folder {
    const kind = core.media.kindOf(path);
    if (!kind.plays()) return null;
    const parent = std.fs.path.dirname(path);
    const name = std.fs.path.basename(path);
    var dir = std.Io.Dir.cwd().openDir(io, parent orelse ".", .{ .iterate = true }) catch return null;
    defer dir.close(io);
    var files: std.ArrayList([]const u8) = .empty;
    var entries = dir.iterate();
    while (entries.next(io) catch null) |entry| {
        if (files.items.len >= max_files) break;
        if (entry.kind == .directory or entry.name[0] == '.' or core.media.kindOf(entry.name) != kind) continue;
        if (std.mem.eql(u8, entry.name, name)) continue; // added as it was named
        try files.append(a, if (parent) |p| try std.fs.path.join(a, &.{ p, entry.name }) else try a.dupe(u8, entry.name));
    }
    const own = try a.dupe(u8, path);
    try files.append(a, own);
    std.mem.sort([]const u8, files.items, {}, core.natural.lessThan);
    const index = for (files.items, 0..) |file, i| {
        if (file.ptr == own.ptr) break i;
    } else unreachable; // it was just added
    return .{ .files = files.items, .index = index };
}

pub fn savePlaylist(io: std.Io, gpa: std.mem.Allocator, path: []const u8, files: []const [:0]const u8) !void {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try core.m3u.write(&out.writer, files);
    try replace.file(io, path, out.written());
}

const Finder = struct {
    io: std.Io,
    a: std.mem.Allocator,
    media: std.ArrayList([]const u8) = .empty,
    listed: std.ArrayList([]const u8) = .empty,
    subtitles: std.ArrayList([]const u8) = .empty,
    /// Named outright but of no kind known: played only when nothing else is.
    unknown: std.ArrayList([]const u8) = .empty,
    left: usize = max_entries,

    fn add(f: *Finder, path: []const u8) !void {
        if (core.uri.isLink(path)) return f.listed.append(f.a, try f.a.dupe(u8, path));
        if (std.Io.Dir.cwd().openDir(f.io, path, .{ .iterate = true })) |opened| {
            var dir = opened;
            defer dir.close(f.io);
            return f.addFolder(dir, path);
        } else |_| {}
        const kind = core.media.kindOf(path);
        if (kind == .playlist) return f.addPlaylist(path);
        const list = f.listFor(kind) orelse &f.unknown;
        try list.append(f.a, try f.a.dupe(u8, path));
    }

    fn addFolder(f: *Finder, dir: std.Io.Dir, path: []const u8) !void {
        var walker = try dir.walkSelectively(f.a);
        defer walker.deinit();
        while (f.left > 0 and f.media.items.len < max_files) {
            f.left -= 1;
            // A folder that can't be read is passed over, not the rest.
            var entry = (walker.next(f.io) catch continue) orelse return;
            // Among the hidden are the "._" files macOS leaves beside each
            // video, and the folders a drive keeps what was deleted in.
            if (entry.basename[0] == '.') continue;
            // Some network drives don't say what is a folder.
            if (entry.kind == .unknown) entry.kind = (entry.dir.statFile(f.io, entry.basename, .{ .follow_symlinks = false }) catch continue).kind;
            if (entry.kind == .directory) {
                walker.enter(f.io, entry) catch {}; // Passed over too.
                continue;
            }
            const kind = core.media.kindOf(entry.basename);
            // A folder's subtitles belong to its videos, which find their own.
            if (!kind.plays()) continue;
            try f.media.append(f.a, try std.fs.path.join(f.a, &.{ path, entry.path }));
        }
    }

    fn addPlaylist(f: *Finder, path: []const u8) !void {
        const text = std.Io.Dir.cwd().readFileAlloc(f.io, path, f.a, .limited(8 << 20)) catch |e| switch (e) {
            error.OutOfMemory => |oom| return oom,
            else => return,
        };
        if (core.m3u.isStream(text)) return f.listed.append(f.a, try f.a.dupe(u8, path));
        try f.listed.appendSlice(f.a, try core.m3u.parse(f.a, text, std.fs.path.dirname(path) orelse "."));
    }

    fn listFor(f: *Finder, kind: Kind) ?*std.ArrayList([]const u8) {
        return switch (kind) {
            .video, .audio => &f.media,
            .subtitle => &f.subtitles,
            .playlist, .other => null,
        };
    }

    fn finish(f: *Finder) !Found {
        if (f.media.items.len + f.listed.items.len + f.subtitles.items.len == 0) f.media = f.unknown;
        std.mem.sort([]const u8, f.media.items, {}, core.natural.lessThan);
        std.mem.sort([]const u8, f.subtitles.items, {}, core.natural.lessThan);
        try f.media.appendSlice(f.a, f.listed.items);
        return .{ .media = f.media.items, .subtitles = f.subtitles.items };
    }
};

const testing = std.testing;

const Fixture = struct {
    tmp: testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    root: []const u8,

    fn init(files: []const []const u8) !Fixture {
        var fx: Fixture = .{ .tmp = testing.tmpDir(.{}), .arena = .init(testing.allocator), .root = "" };
        fx.root = try std.fmt.allocPrint(fx.arena.allocator(), ".zig-cache/tmp/{s}", .{fx.tmp.sub_path});
        for (files) |name| {
            if (std.fs.path.dirname(name)) |dir| try fx.tmp.dir.createDirPath(testing.io, dir);
            try fx.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = "" });
        }
        return fx;
    }

    fn deinit(fx: *Fixture) void {
        fx.arena.deinit();
        fx.tmp.cleanup();
    }

    fn find(fx: *Fixture, names: []const []const u8) !Found {
        const a = fx.arena.allocator();
        const paths = try a.alloc([]const u8, names.len);
        for (names, paths) |name, *path| path.* = try std.fs.path.join(a, &.{ fx.root, name });
        return media_files.find(testing.io, a, paths);
    }

    fn expect(fx: *Fixture, want: []const []const u8, got: []const []const u8) !void {
        try testing.expectEqual(want.len, got.len);
        for (want, got) |w, g| try testing.expectEqualStrings(w, g[fx.root.len + 1 ..]);
    }
};
const media_files = @This();

test "files dropped in any order play sorted, with subtitles set apart" {
    var fx: Fixture = try .init(&.{ "E10.mkv", "E2.mkv", "E1.mp4", "E1.srt", "cover.jpg" });
    defer fx.deinit();
    const found = try fx.find(&.{ "E10.mkv", "cover.jpg", "E1.srt", "E2.mkv", "E1.mp4" });
    try fx.expect(&.{ "E1.mp4", "E2.mkv", "E10.mkv" }, found.media);
    try fx.expect(&.{"E1.srt"}, found.subtitles);
}

test "a folder gives its videos, folders inside it too, and nothing hidden" {
    var fx: Fixture = try .init(&.{ "Show/S2/E1.mkv", "Show/S1/E2.mkv", "Show/S1/._E2.mkv", "Show/S1/E2.srt", "Show/info.txt", "Show/.Trash-1000/files/E3.mkv" });
    defer fx.deinit();
    const found = try fx.find(&.{"Show"});
    try fx.expect(&.{ "Show/S1/E2.mkv", "Show/S2/E1.mkv" }, found.media);
    try testing.expectEqual(0, found.subtitles.len);
    // Named outright, it is meant.
    try fx.expect(&.{"Show/.Trash-1000/files/E3.mkv"}, (try fx.find(&.{"Show/.Trash-1000"})).media);
}

test "a path is made absolute, a link to a file becomes its path, and any other is not touched" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const path = try absolute(testing.io, a, "x/../film.mkv");
    try testing.expect(std.fs.path.isAbsolute(path) and std.mem.endsWith(u8, path, "/film.mkv") and std.mem.indexOf(u8, path, "..") == null);
    try testing.expectEqualStrings("/v/My Film.mkv", try absolute(testing.io, a, "file:///v/My%20Film.mkv"));
    for ([_][]const u8{ "/v/a.mkv", "https://example.com/a.mkv" }) |same| try testing.expectEqualStrings(same, try absolute(testing.io, a, same));
}

test "a video is found among the others in its folder" {
    var fx: Fixture = try .init(&.{ "E10.mkv", "E2.mp4", "E1.mkv", "E1.srt", "theme.mp3", ".hidden.mkv", "Extras/E3.mkv", "cover.jpg" });
    defer fx.deinit();
    const a = fx.arena.allocator();
    const folder = (try folderOf(testing.io, a, try std.fs.path.join(a, &.{ fx.root, "E2.mp4" }))).?;
    try fx.expect(&.{ "E1.mkv", "E2.mp4", "E10.mkv" }, folder.files);
    try testing.expectEqual(1, folder.index);
    const music = (try folderOf(testing.io, a, try std.fs.path.join(a, &.{ fx.root, "theme.mp3" }))).?;
    try fx.expect(&.{"theme.mp3"}, music.files);
}

test "what isn't a video or music file in a folder has no folder" {
    const a = testing.allocator;
    try testing.expectEqual(null, try folderOf(testing.io, a, "https://example.com/film.mkv"));
    try testing.expectEqual(null, try folderOf(testing.io, a, "/no/such/folder/film.mkv"));
    try testing.expectEqual(null, try folderOf(testing.io, a, "build.zig"));
}

test "a saved playlist opens in its own order" {
    var fx: Fixture = try .init(&.{ "b.mkv", "a.mkv" });
    defer fx.deinit();
    const a = fx.arena.allocator();
    const list = try std.fs.path.join(a, &.{ fx.root, "mine.m3u8" });
    try savePlaylist(testing.io, testing.allocator, list, &.{ "/v/b.mkv", "/v/a.mkv" });
    const found = try find(testing.io, a, &.{list});
    try testing.expectEqualDeep(&[_][]const u8{ "/v/b.mkv", "/v/a.mkv" }, found.media);
}

test "a list of one video's pieces plays as that video" {
    var fx: Fixture = try .init(&.{});
    defer fx.deinit();
    try fx.tmp.dir.writeFile(testing.io, .{ .sub_path = "film.m3u8", .data = "#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\n0.ts\n#EXTINF:10,\n1.ts\n" });
    try fx.expect(&.{"film.m3u8"}, (try fx.find(&.{"film.m3u8"})).media);
}

test "a file of no known kind plays when it is all there is" {
    var fx: Fixture = try .init(&.{"recording"});
    defer fx.deinit();
    try fx.expect(&.{"recording"}, (try fx.find(&.{"recording"})).media);
}

test "a folder that can't be read doesn't hide the videos after it" {
    var fx: Fixture = try .init(&.{ "a/1.mkv", "b/2.mkv", "c/3.mkv", "d/4.mkv" });
    defer fx.deinit();
    const io = testing.io;
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    var closed = try fx.tmp.dir.openDir(io, "b", .{ .iterate = true });
    defer closed.close(io);
    try closed.setPermissions(io, .fromMode(0));
    defer closed.setPermissions(io, .fromMode(0o755)) catch {};
    try fx.expect(&.{ "a/1.mkv", "c/3.mkv", "d/4.mkv" }, (try media_files.find(io, fx.arena.allocator(), &.{fx.root})).media);
}

test "looking through folders comes to an end" {
    var fx: Fixture = try .init(&.{ "1.txt", "2.txt", "3.txt", "4.txt", "5.txt" });
    defer fx.deinit();
    var finder: Finder = .{ .io = testing.io, .a = fx.arena.allocator(), .left = 3 };
    try finder.add(fx.root);
    try testing.expectEqual(0, finder.left);
}
