//! Left to itself, mpv opens every subtitle whose name holds the video's: for "E1", those of E10 to E19 and E100 to E199 too, which takes seconds.
const std = @import("std");
const core = @import("zeno-core");

/// Folders that releases keep subtitles in, beside the video.
pub const folders = [_][]const u8{ "subs", "Subs", "subtitles", "Subtitles", "sub", "Sub" };

pub const Beside = struct {
    /// Other episodes' are among them, so mpv is to take only those named
    /// just as the video is.
    crowded: bool = false,
    /// The video's own that mpv then misses, sorted.
    missed: []const [:0]const u8 = &.{},
};

pub fn beside(io: std.Io, a: std.mem.Allocator, video: []const u8) error{OutOfMemory}!Beside {
    if (core.uri.isLink(video)) return .{};
    const parent = std.fs.path.dirname(video) orelse ".";
    var missed: std.ArrayList([:0]const u8) = .empty;
    var crowded = false;
    for ([_][]const u8{""} ++ folders) |folder| {
        const path = try std.fs.path.join(a, &.{ parent, folder });
        var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch continue;
        defer dir.close(io);
        var entries = dir.iterate();
        while (entries.next(io) catch null) |entry| {
            if (entry.kind == .directory or core.media.kindOf(entry.name) != .subtitle) continue;
            switch (core.media.subtitleOf(video, entry.name)) {
                .other_episode => crowded = true,
                .loose => try missed.append(a, try std.fs.path.joinZ(a, &.{ path, entry.name })),
                .named, .unrelated => {},
            }
        }
    }
    if (!crowded) return .{};
    std.mem.sort([:0]const u8, missed.items, {}, struct {
        fn lessThan(_: void, x: [:0]const u8, y: [:0]const u8) bool {
            return core.natural.lessThan({}, x, y);
        }
    }.lessThan);
    return .{ .crowded = true, .missed = missed.items };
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

test "with no other episodes, mpv is left to look by itself" {
    try expectBeside(&.{ "E1.srt", "E1.1080p.srt", "E2.srt", "E10.mkv" }, false, &.{});
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expect(!(try beside(testing.io, arena.allocator(), "https://example.com/E1.mkv")).crowded);
    try testing.expect(!(try beside(testing.io, arena.allocator(), "/no/such/folder/E1.mkv")).crowded);
}
