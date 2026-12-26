const std = @import("std");
const core = @import("zeno-core");
const Errand = @import("errand.zig").Errand;
const media_files = @import("media_files.zig");

/// Looks for what there is to play in what a person opened, and hands it over
/// as it is found: a drive that is far away takes seconds for many folders,
/// and the first file can play long before that.
const Search = @This();

pub const Running = Errand(Search);

/// What there is to take.
pub const Found = struct {
    /// Those found since the last time, in the order they play in.
    files: []const []const u8,
    /// Null while there may be more.
    end: ?End,
};

pub const End = struct {
    /// The one file there was, which isn't among `Found.files`. When it was
    /// named itself the rest of its folder is with it.
    only: ?media_files.Folder = null,
    /// Those opened with the files, sorted.
    subtitles: []const []const u8 = &.{},
    /// What playlists among them call their links.
    names: []const core.m3u.Name = &.{},
    /// Some of the subtitles are in no folder that has one of the files.
    astray: bool = false,
    out_of_memory: bool = false,
};

paths: []const []const u8,
/// Whether a file opened alone brings the rest of its folder.
with_folder: bool,
/// Guarded by the errand's lock.
fresh: std.ArrayList([]const u8) = .empty,
/// The thread's, until it has come to its end.
end: End = .{},

/// What is found is told of by `news`, on any thread, and taken with `take`.
/// Without it all is found on return. `gpa` must be safe to use from any
/// thread, and outlive the app.
pub fn start(gpa: std.mem.Allocator, io: std.Io, paths: []const []const u8, with_folder: bool, news: ?core.Callback) error{OutOfMemory}!*Running {
    const e: *Running = try .create(gpa, io, .{ .paths = &.{}, .with_folder = with_folder });
    errdefer e.drop();
    const a = e.arena.allocator();
    const own = try a.alloc([]const u8, paths.len);
    for (paths, own) |path, *copy| copy.* = try a.dupe(u8, path);
    e.task.paths = own;
    e.start(news);
    return e;
}

/// It lives as long as the errand.
pub fn take(e: *Running) Found {
    e.monitor.lock();
    defer e.monitor.unlock();
    const s = &e.task;
    defer s.fresh = .empty;
    if (e.running) return .{ .files = s.fresh.items, .end = null };
    s.end.out_of_memory = e.failed;
    return .{ .files = s.fresh.items, .end = s.end };
}

/// On the errand's thread.
pub fn run(s: *Search, e: *Running) error{OutOfMemory}!void {
    const a = e.arena.allocator();
    var finder: media_files.Finder = try .init(e.monitor.io, a, s.paths, &e.dropped);
    defer {
        s.end.subtitles = finder.subtitles.items;
        s.end.names = finder.names.items;
    }
    const first = try finder.next() orelse return;
    var all: std.ArrayList([]const u8) = .empty;
    var following: ?[]const u8 = first;

    // Alone, it is played with the subtitles and brings its folder, so then it
    // waits until that is known. The first of a folder has nothing to wait for.
    const named = isAmong(s.paths, first);
    if (named or hasSubtitles(s.paths)) {
        following = try finder.next() orelse {
            const folder = if (named and s.with_folder) try media_files.folderOf(e.monitor.io, a, first) else null;
            // Without its folder the file still plays.
            s.end.only = folder orelse .{ .files = try a.dupe([]const u8, &.{first}), .index = 0 };
            return;
        };
        try s.hand(e, first);
        try all.append(a, first);
    }

    while (following) |path| : (following = try finder.next()) {
        try s.hand(e, path);
        try all.append(a, path);
    }
    s.end.astray = for (finder.subtitles.items) |path| {
        if (!isBesideOne(path, all.items)) break true;
    } else false;
}

fn hand(s: *Search, e: *Running, path: []const u8) !void {
    e.monitor.lock();
    defer e.monitor.unlock();
    try s.fresh.append(e.arena.allocator(), path);
    // Those that follow before it is taken are taken with it.
    if (s.fresh.items.len == 1) e.tell();
}

fn isAmong(paths: []const []const u8, path: []const u8) bool {
    return for (paths) |one| {
        if (std.mem.eql(u8, one, path)) break true;
    } else false;
}

fn hasSubtitles(paths: []const []const u8) bool {
    return for (paths) |path| {
        if (core.media.kindOf(path) == .subtitle) break true;
    } else false;
}

fn isBesideOne(path: []const u8, media: []const []const u8) bool {
    const folder = std.fs.path.dirname(path) orelse "";
    return for (media) |one| {
        if (std.mem.eql(u8, folder, std.fs.path.dirname(one) orelse "")) break true;
    } else false;
}

const testing = std.testing;
const TestDrive = @import("TestDrive.zig");

const Fixture = struct {
    tmp: testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    drive: TestDrive,
    told: std.atomic.Value(u32),

    fn init(fx: *Fixture, files: []const []const u8) !void {
        fx.* = .{ .tmp = testing.tmpDir(.{}), .arena = .init(testing.allocator), .drive = undefined, .told = .init(0) };
        fx.drive.init(&fx.tmp.sub_path);
        for (files) |name| {
            if (std.fs.path.dirname(name)) |dir| try fx.tmp.dir.createDirPath(testing.io, dir);
            try fx.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = "" });
        }
    }

    fn deinit(fx: *Fixture) void {
        fx.drive.deinit();
        fx.arena.deinit();
        fx.tmp.cleanup();
    }

    fn start(fx: *Fixture, names: []const []const u8, with_folder: bool) !*Running {
        const a = fx.arena.allocator();
        const paths = try a.alloc([]const u8, names.len);
        for (names, paths) |name, *path| path.* = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/{s}", .{ fx.tmp.sub_path, name });
        return Search.start(fx.drive.allocator(), fx.drive.io(), paths, with_folder, .of(fx, tell));
    }

    fn tell(fx: *Fixture) void {
        _ = fx.told.fetchAdd(1, .acq_rel);
    }

    /// All there is, once it has come to its end.
    fn takeAll(fx: *Fixture, e: *Running, files: *std.ArrayList([]const u8)) !End {
        fx.drive.answerAll();
        for (0..15_000) |_| {
            const found = take(e);
            try files.appendSlice(fx.arena.allocator(), found.files);
            if (found.end) |end| return end;
            try testing.io.sleep(.fromMilliseconds(1), .awake);
        }
        return error.NeverHappened;
    }

    fn expect(want: []const []const u8, got: []const []const u8) !void {
        try testing.expectEqual(want.len, got.len);
        for (want, got) |w, g| try testing.expect(std.mem.endsWith(u8, g, w));
    }
};

test "a folder's first file is there while the drive still thinks about the second" {
    var fx: Fixture = undefined;
    try fx.init(&.{ "Films/A/a.mkv", "Films/B/b.mkv", "Films/C/c.mkv" });
    defer fx.deinit();
    const e = try fx.start(&.{"Films"}, true);
    defer e.drop();
    fx.drive.answer(2);
    try TestDrive.waitFor(&fx.told, 1);
    const found = take(e);
    try Fixture.expect(&.{"A/a.mkv"}, found.files);
    try testing.expectEqual(null, found.end);

    var rest: std.ArrayList([]const u8) = .empty;
    const end = try fx.takeAll(e, &rest);
    try Fixture.expect(&.{ "B/b.mkv", "C/c.mkv" }, rest.items);
    try testing.expectEqual(null, end.only);
    try testing.expect(!fx.drive.wasFrozen());
}

test "a file opened alone comes with its folder and the subtitles given with it, all at once" {
    var fx: Fixture = undefined;
    try fx.init(&.{ "E1.mkv", "E2.mkv", "E3.mkv", "x.srt", "nothing/note.txt" });
    defer fx.deinit();
    var files: std.ArrayList([]const u8) = .empty;
    {
        const e = try fx.start(&.{ "E2.mkv", "x.srt", "nothing" }, true);
        defer e.drop();
        const end = try fx.takeAll(e, &files);
        try testing.expectEqual(0, files.items.len);
        try Fixture.expect(&.{ "E1.mkv", "E2.mkv", "E3.mkv" }, end.only.?.files);
        try testing.expectEqual(1, end.only.?.index);
        try Fixture.expect(&.{"x.srt"}, end.subtitles);
    }
    {
        // Added to a list it comes by itself.
        const e = try fx.start(&.{"E2.mkv"}, false);
        defer e.drop();
        try Fixture.expect(&.{"E2.mkv"}, (try fx.takeAll(e, &files)).only.?.files);
    }
}

test "subtitles that no file will find by itself are told of" {
    var fx: Fixture = undefined;
    try fx.init(&.{ "a/1.mkv", "a/2.mkv", "a/1.srt", "b/1.srt" });
    defer fx.deinit();
    for ([_][]const u8{ "a/1.srt", "b/1.srt" }, [_]bool{ false, true }) |subtitle, astray| {
        var files: std.ArrayList([]const u8) = .empty;
        const e = try fx.start(&.{ "a", subtitle }, true);
        defer e.drop();
        try testing.expectEqual(astray, (try fx.takeAll(e, &files)).astray);
        try Fixture.expect(&.{ "1.mkv", "2.mkv" }, files.items);
    }
}

test "without the memory for it a search ends and says so, wherever that happens" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const u8{ "a.mkv", "b.mkv", "b.srt" }) |name| try tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = "" });
    var buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    var i: usize = 0;
    while (true) : (i += 1) {
        // An arena takes much at a time, so some of what it asks for is refused too.
        var short: testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = i });
        const e = Search.start(short.allocator(), testing.io, &.{path}, true, null) catch continue;
        defer e.drop();
        const found = take(e);
        if (!short.has_induced_failure) return testing.expectEqual(2, found.files.len);
        try testing.expect(found.end.?.out_of_memory);
    }
}
