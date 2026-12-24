//! Left to itself, mpv opens every subtitle whose name holds the video's: for "E1", those of E10 to E19 and E100 to E199 too, which takes seconds.
const std = @import("std");
const core = @import("zeno-core");

/// Folders that releases keep subtitles in, beside the video, in any case.
const folder_names = [_][]const u8{ "subs", "subtitles", "sub" };

pub const Beside = struct {
    /// Other episodes' are among them, so mpv is to take only those named
    /// just as the video is.
    crowded: bool = false,
    /// The video's own that mpv then misses, sorted.
    missed: []const [:0]const u8 = &.{},
    /// Those of the folders that are there, by their names.
    folders: []const [:0]const u8 = &.{},
};

pub fn beside(io: std.Io, a: std.mem.Allocator, video: []const u8) error{OutOfMemory}!Beside {
    if (core.uri.isLink(video)) return .{};
    var search: Search = .{ .io = io, .a = a, .video = video };
    const parent = std.fs.path.dirname(video) orelse ".";
    try search.look(parent, true);
    for (search.folders.items) |folder| try search.look(try std.fs.path.join(a, &.{ parent, folder }), false);

    if (!search.crowded) return .{ .folders = search.folders.items };
    std.mem.sort([:0]const u8, search.missed.items, {}, struct {
        fn lessThan(_: void, x: [:0]const u8, y: [:0]const u8) bool {
            return core.natural.lessThan({}, x, y);
        }
    }.lessThan);
    return .{ .crowded = true, .missed = search.missed.items, .folders = search.folders.items };
}

const Search = struct {
    io: std.Io,
    a: std.mem.Allocator,
    video: []const u8,
    crowded: bool = false,
    missed: std.ArrayList([:0]const u8) = .empty,
    folders: std.ArrayList([:0]const u8) = .empty,

    fn look(s: *Search, path: []const u8, with_folders: bool) !void {
        var dir = std.Io.Dir.cwd().openDir(s.io, path, .{ .iterate = true }) catch return;
        defer dir.close(s.io);
        var entries = dir.iterate();
        while (entries.next(s.io) catch null) |entry| {
            if (with_folders and isFolder(entry.name)) try s.folders.append(s.a, try s.a.dupeSentinel(u8, entry.name, 0));
            if (entry.kind == .directory or core.media.kindOf(entry.name) != .subtitle) continue;
            switch (core.media.subtitleOf(s.video, entry.name)) {
                .other_episode => s.crowded = true,
                .loose => try s.missed.append(s.a, try std.fs.path.joinZ(s.a, &.{ path, entry.name })),
                .named, .unrelated => {},
            }
        }
    }
};

fn isFolder(name: []const u8) bool {
    for (folder_names) |one| if (std.ascii.eqlIgnoreCase(one, name)) return true;
    return false;
}

const testing = std.testing;

fn expectBeside(files: []const []const u8, crowded: bool, missed: []const []const u8) !void {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (files) |name| {
        if (std.fs.path.dirname(name)) |dir| try tmp.dir.createDirPath(testing.io, dir);
        try tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = "" });
    }
    const found = try beside(testing.io, a, try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/E1.mkv", .{tmp.sub_path}));
    try testing.expectEqual(crowded, found.crowded);
    try testing.expectEqual(missed.len, found.missed.len);
    for (missed, found.missed) |want, got| try testing.expect(std.mem.endsWith(u8, got, want));
}

test "other episodes' subtitles are noticed, and the video's own kept" {
    try expectBeside(&.{ "E1.srt", "E1.en.srt", "E1.1080p.srt", "E10.srt", "E100.srt" }, true, &.{"E1.1080p.srt"});
    try expectBeside(&.{ "E1.srt", "Subs/E10.srt", "Subs/E1 full.srt" }, true, &.{"Subs/E1 full.srt"});
}

test "only folders for subtitles that are there are named, each once and as it is written" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "SUBS", "extras" }) |name| try tmp.dir.createDirPath(testing.io, name);
    const found = try beside(testing.io, a, try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/E1.mkv", .{tmp.sub_path}));
    try testing.expectEqual(1, found.folders.len);
    try testing.expectEqualStrings("SUBS", found.folders[0]);
}

test "with no other episodes, mpv is left to look by itself" {
    try expectBeside(&.{ "E1.srt", "E1.1080p.srt", "E2.srt", "E10.mkv" }, false, &.{});
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expect(!(try beside(testing.io, arena.allocator(), "https://example.com/E1.mkv")).crowded);
    try testing.expect(!(try beside(testing.io, arena.allocator(), "/no/such/folder/E1.mkv")).crowded);
}
