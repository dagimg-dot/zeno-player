const std = @import("std");
const core = @import("zeno-core");
const replace = @import("replace.zig");

const Kind = core.media.Kind;

/// Enough for any library, and an end to a drop of a whole disk.
const max_files = 20_000;
/// Of any kind: folders full of other things are given up on in a second or so.
const max_entries = 200_000;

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

pub fn savePlaylist(io: std.Io, gpa: std.mem.Allocator, path: []const u8, files: []const [:0]const u8, names: *const core.LinkNames) !void {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try core.m3u.write(&out.writer, files, names);
    try replace.file(io, path, out.written());
}

/// Goes through files and folders in the order they play in, and asks the
/// drive no more than it takes to know the next. Files sort by name, those of
/// all folders together; what playlists list keeps its own order, after them.
pub const Finder = struct {
    io: std.Io,
    /// An arena's.
    a: std.mem.Allocator,
    /// As they were given. Those the first pass is done with are gone.
    paths: []const []const u8,
    dropped: *const std.atomic.Value(bool),
    /// What each folder gave, sorted, without what was gone through.
    ahead: std.PriorityQueue([]const Step, void, firstOrder) = .empty,
    listed: []const []const u8 = &.{},
    /// Sorted, and all there once `next` has given the last file.
    subtitles: std.ArrayList([]const u8) = .empty,
    /// What the playlists call their links; all there as the subtitles are.
    names: std.ArrayList(core.m3u.Name) = .empty,
    /// Named outright but of no kind known: played only when nothing else is.
    unknown: std.ArrayList([]const u8) = .empty,
    found_any: bool = false,
    files_left: usize = max_files,
    entries_left: usize = max_entries,

    const Step = struct {
        /// A folder's ends in a separator. No path in it sorts before it, so
        /// it is soon enough to look inside when it is the first of all.
        path: []const u8,
        what: enum { named, folder, file },

        fn lessThan(_: void, x: Step, y: Step) bool {
            return core.natural.lessThan({}, x.path, y.path);
        }
    };

    fn firstOrder(_: void, x: []const Step, y: []const Step) std.math.Order {
        return core.natural.order(x[0].path, y[0].path);
    }

    /// It gives up soon after `dropped` is set.
    pub fn init(io: std.Io, a: std.mem.Allocator, paths: []const []const u8, dropped: *const std.atomic.Value(bool)) error{OutOfMemory}!Finder {
        var f: Finder = .{ .io = io, .a = a, .paths = paths, .dropped = dropped };
        var steps: std.ArrayList(Step) = .empty;
        for (paths) |path| if (!core.uri.isLink(path)) try steps.append(a, .{ .path = path, .what = .named });
        try f.add(steps.items);
        return f;
    }

    fn add(f: *Finder, steps: []Step) !void {
        if (steps.len == 0) return;
        std.mem.sort(Step, steps, {}, Step.lessThan);
        try f.ahead.push(f.a, steps);
    }

    /// Null after the last.
    pub fn next(f: *Finder) error{OutOfMemory}!?[]const u8 {
        const path = try f.nextSorted() orelse try f.nextListed() orelse return null;
        f.found_any = true;
        return path;
    }

    fn nextSorted(f: *Finder) !?[]const u8 {
        while (f.ahead.pop()) |steps| {
            if (f.dropped.load(.acquire)) return null;
            const step = steps[0];
            if (steps.len > 1) try f.ahead.push(f.a, steps[1..]);
            switch (step.what) {
                .file => return step.path,
                .folder => if (!f.isFull()) {
                    _ = try f.enter(step.path);
                },
                .named => if (!try f.enter(step.path)) switch (core.media.kindOf(step.path)) {
                    .video, .audio => return step.path,
                    .subtitle => try f.subtitles.append(f.a, step.path),
                    .playlist => {}, // Read after all else.
                    .other => try f.unknown.append(f.a, step.path),
                },
            }
        }
        return null;
    }

    /// False when it isn't a folder, or can't be read.
    fn enter(f: *Finder, path: []const u8) !bool {
        var dir = std.Io.Dir.cwd().openDir(f.io, path, .{ .iterate = true }) catch return false;
        defer dir.close(f.io);
        var buffer: [32 << 10]u8 align(@alignOf(usize)) = undefined;
        var entries: std.Io.Dir.Reader = .init(dir, &buffer);
        var steps: std.ArrayList(Step) = .empty;
        while (!f.isFull() and !f.dropped.load(.acquire)) {
            f.entries_left -= 1;
            const entry = (entries.next(f.io) catch break) orelse break;
            // Among the hidden are the "._" files macOS leaves beside each
            // video, and the folders a drive keeps what was deleted in.
            if (entry.name[0] == '.') continue;
            // Some network drives don't say what is a folder.
            const kind = if (entry.kind != .unknown) entry.kind else (dir.statFile(f.io, entry.name, .{ .follow_symlinks = false }) catch continue).kind;
            if (kind == .directory) {
                try steps.append(f.a, .{ .path = try std.fs.path.join(f.a, &.{ path, entry.name, std.fs.path.sep_str }), .what = .folder });
                continue;
            }
            // A folder's subtitles belong to its videos, which find their own.
            if (!core.media.kindOf(entry.name).plays()) continue;
            f.files_left -= 1;
            try steps.append(f.a, .{ .path = try std.fs.path.join(f.a, &.{ path, entry.name }), .what = .file });
        }
        try f.add(steps.items);
        return true;
    }

    fn isFull(f: *const Finder) bool {
        return f.files_left == 0 or f.entries_left == 0;
    }

    /// The links, and what is in the playlists.
    fn nextListed(f: *Finder) !?[]const u8 {
        while (f.listed.len == 0) {
            if (f.dropped.load(.acquire)) return null;
            if (f.paths.len == 0) {
                if (f.found_any or f.subtitles.items.len > 0 or f.unknown.items.len == 0) return null;
                f.listed = f.unknown.items;
                break;
            }
            const path = f.paths[0];
            f.paths = f.paths[1..];
            if (core.uri.isLink(path)) return path;
            if (core.media.kindOf(path) == .playlist) f.listed = try f.readPlaylist(path);
        }
        defer f.listed = f.listed[1..];
        return f.listed[0];
    }

    fn readPlaylist(f: *Finder, path: []const u8) ![]const []const u8 {
        const text = std.Io.Dir.cwd().readFileAlloc(f.io, path, f.a, .limited(8 << 20)) catch |e| switch (e) {
            error.OutOfMemory => |oom| return oom,
            else => return &.{},
        };
        if (core.m3u.isStream(text)) return f.a.dupe([]const u8, &.{path});
        const list = try core.m3u.parse(f.a, text, std.fs.path.dirname(path) orelse ".");
        try f.names.appendSlice(f.a, list.names);
        return list.paths;
    }
};

const testing = std.testing;
const TestDrive = @import("TestDrive.zig");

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
        return findAll(a, paths);
    }

    fn expect(fx: *Fixture, want: []const []const u8, got: []const []const u8) !void {
        try testing.expectEqual(want.len, got.len);
        for (want, got) |w, g| try testing.expectEqualStrings(w, g[fx.root.len + 1 ..]);
    }
};

const Found = struct { media: []const []const u8, subtitles: []const []const u8 };

const never: std.atomic.Value(bool) = .init(false);

fn findAll(a: std.mem.Allocator, paths: []const []const u8) !Found {
    var finder: Finder = try .init(testing.io, a, paths, &never);
    var media: std.ArrayList([]const u8) = .empty;
    while (try finder.next()) |path| try media.append(a, path);
    return .{ .media = media.items, .subtitles = finder.subtitles.items };
}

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
    try savePlaylist(testing.io, testing.allocator, list, &.{ "/v/b.mkv", "/v/a.mkv" }, &.init(testing.allocator));
    const found = try findAll(a, &.{list});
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
    try fx.expect(&.{ "a/1.mkv", "c/3.mkv", "d/4.mkv" }, (try findAll(fx.arena.allocator(), &.{fx.root})).media);
}

test "looking through folders comes to an end" {
    var fx: Fixture = try .init(&.{ "1.txt", "2.txt", "3.txt", "4.txt", "5.txt" });
    defer fx.deinit();
    var finder: Finder = try .init(testing.io, fx.arena.allocator(), &.{fx.root}, &never);
    finder.entries_left = 3;
    try testing.expectEqual(null, try finder.next());
    try testing.expectEqual(0, finder.entries_left);
}

test "of too many files the first are taken, and the ones named outright all the same" {
    var fx: Fixture = try .init(&.{ "a/1.mkv", "a/2.mkv", "b/3.mkv", "b/4.mkv", "c/5.mkv", "z.mkv" });
    defer fx.deinit();
    const a = fx.arena.allocator();
    var finder: Finder = try .init(testing.io, a, &.{ try std.fs.path.join(a, &.{ fx.root, "z.mkv" }), fx.root }, &never);
    finder.files_left = 3;
    var found: std.ArrayList([]const u8) = .empty;
    while (try finder.next()) |path| try found.append(a, path);
    try testing.expectEqual(4, found.items.len);
    try fx.expect(&.{ "a/1.mkv", "a/2.mkv" }, found.items[0..2]);
    try fx.expect(&.{"z.mkv"}, found.items[3..]);
}

test "links and playlists play after the files dropped with them, in their own order" {
    var fx: Fixture = try .init(&.{ "b.mkv", "a.mkv", "list.m3u/inside.mkv", "sub/c.mkv", "sub/d.mkv" });
    defer fx.deinit();
    const a = fx.arena.allocator();
    try fx.tmp.dir.writeFile(testing.io, .{ .sub_path = "two.m3u8", .data = "sub/d.mkv\nsub/c.mkv\n" });
    var paths: [5][]const u8 = undefined;
    for ([_][]const u8{ "two.m3u8", "b.mkv", "", "list.m3u", "a.mkv" }, &paths) |name, *path| path.* = try std.fs.path.join(a, &.{ fx.root, name });
    paths[2] = "https://example.com/film.mkv";
    const found = (try findAll(a, &paths)).media;
    try fx.expect(&.{ "a.mkv", "b.mkv", "list.m3u/inside.mkv", "sub/d.mkv", "sub/c.mkv" }, found[0..5]);
    try testing.expectEqualStrings("https://example.com/film.mkv", found[5]);
    try testing.expectEqual(6, found.len);
}

/// Names that sort oddly beside each other: alike but for case or zeros,
/// before and after the end of a folder, and not in any language.
const odd_names = [_][]const u8{
    "a",        "A",      "a1",      "a01",     "a 1",      "a-1",      "a.b",      "S1",       "S01",     "s1",     "S1 extra",  "1",
    "01",       "001",    "10",      "2",       "!x",       "~x",       "(x)",      " x",       "x.mkv",   "X.mkv",  "x.mkv.mp4", "x 1.mkv",
    "1.mkv",    "01.mkv", "10.mkv",  "2.mp3",   "\x01",     "\xff\xfe", "\xff.mkv", "\u{12A0}", ".hidden", ".x.mkv", "x.srt",     "list.m3u",
    "a.mkv",    "A.mkv",  "a01.mkv", "a1b.mkv",
    "é",
    "a\nb.mkv", "-.mkv",  "a_b.mkv", "x.",      "\xc3.mkv", "a..mkv",   "#.mkv",
};

/// What is under `path` the plain way: all of it, and then sorted.
fn listSorted(a: std.mem.Allocator, paths: []const []const u8) ![]const []const u8 {
    var all: std.ArrayList([]const u8) = .empty;
    var folders: std.ArrayList([]const u8) = .empty;
    for (paths) |path| {
        const kind = (try std.Io.Dir.cwd().statFile(testing.io, path, .{})).kind;
        if (kind == .directory) try folders.append(a, path) else if (core.media.kindOf(path).plays()) try all.append(a, path);
    }
    while (folders.pop()) |path| {
        var dir = try std.Io.Dir.cwd().openDir(testing.io, path, .{ .iterate = true });
        defer dir.close(testing.io);
        var entries = dir.iterate();
        while (try entries.next(testing.io)) |entry| {
            if (entry.name[0] == '.') continue;
            const whole = try std.fs.path.join(a, &.{ path, entry.name });
            if (entry.kind == .directory) try folders.append(a, whole) else if (core.media.kindOf(whole).plays()) try all.append(a, whole);
        }
    }
    std.mem.sort([]const u8, all.items, {}, core.natural.lessThan);
    return all.items;
}

test "whatever the names, files come one by one just as they would be sorted all together" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest; // Others don't allow such names.
    const io = testing.io;
    var prng: std.Random.DefaultPrng = .init(testing.random_seed);
    const random = prng.random();
    var most: usize = 0;
    for (0..60) |_| {
        var fx: Fixture = try .init(&.{});
        defer fx.deinit();
        const a = fx.arena.allocator();
        // Folders and files, each in one of those before it.
        var folders: std.ArrayList([]const u8) = .empty;
        var all: std.ArrayList([]const u8) = .empty;
        try folders.append(a, fx.root);
        for (0..120) |_| {
            const parent = folders.items[random.uintLessThan(usize, folders.items.len)];
            const path = try std.fs.path.join(a, &.{ parent, odd_names[random.uintLessThan(usize, odd_names.len)] });
            const cwd = std.Io.Dir.cwd();
            if (cwd.access(io, path, .{})) |_| continue else |_| {}
            if (random.uintLessThan(u8, 3) == 0) {
                try cwd.createDir(io, path, .default_dir);
                try folders.append(a, path);
            } else try cwd.writeFile(io, .{ .sub_path = path, .data = "" });
            try all.append(a, path);
        }

        // The whole of it, and then a few dropped together, in and beside each other.
        const chosen = try a.alloc([]const u8, 1 + random.uintLessThan(usize, 12));
        for (chosen) |*path| path.* = all.items[random.uintLessThan(usize, all.items.len)];
        for ([_][]const []const u8{ &.{fx.root}, chosen }) |paths| {
            const want = try listSorted(a, paths);
            var got = (try findAll(a, paths)).media;
            // Found when there is nothing else: files of no kind, which the plain way leaves out.
            if (want.len == 0) got = &.{};
            try testing.expectEqual(want.len, got.len);
            for (want, got) |w, g| try testing.expectEqualStrings(w, g);
            most = @max(most, want.len);
        }
    }
    try testing.expect(most > 20);
}

test "the first file is known before the rest of the folders are looked through" {
    var fx: Fixture = try .init(&.{ "Films/A/a.mkv", "Films/B/b.mkv", "Films/C/c.mkv", "Films/D/d.mkv" });
    defer fx.deinit();
    const a = fx.arena.allocator();
    var drive: TestDrive = undefined;
    drive.init("Films");
    defer drive.deinit();
    var finder: Finder = try .init(drive.io(), a, &.{try std.fs.path.join(a, &.{ fx.root, "Films" })}, &never);
    try fx.expect(&.{"Films/A/a.mkv"}, &.{(try finder.next()).?});
    try testing.expectEqual(2, drive.questions);
}

test "a search that nobody waits for any more stops asking" {
    var fx: Fixture = try .init(&.{ "A/a.mkv", "B/b.mkv", "C/c.mkv" });
    defer fx.deinit();
    var dropped: std.atomic.Value(bool) = .init(false);
    var finder: Finder = try .init(testing.io, fx.arena.allocator(), &.{ fx.root, "https://example.com/film.mkv" }, &dropped);
    try testing.expect(try finder.next() != null);
    dropped.store(true, .release);
    try testing.expectEqual(null, try finder.next());
}
