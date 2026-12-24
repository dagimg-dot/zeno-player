const std = @import("std");

/// Replaces the file in one step, so neither a crash nor another Zeno that
/// saves at the same time leaves half of one. A link (into a dotfiles folder)
/// stays a link, and the file it leads to is replaced.
pub fn file(io: std.Io, path: []const u8, data: []const u8) !void {
    var bufs: [2][std.fs.max_path_bytes]u8 = undefined;
    const target = try followed(io, path, &bufs);
    var new = try std.Io.Dir.cwd().createFileAtomic(io, target, .{ .replace = true });
    defer new.deinit(io);
    try new.file.writeStreamingAll(io, data);
    // Or after a power cut the name could be there without what is in it.
    try new.file.sync(io);
    try new.replace(io);
}

fn followed(io: std.Io, path: []const u8, bufs: *[2][std.fs.max_path_bytes]u8) ![]const u8 {
    const most_links = 16;
    var at = path;
    for (0..most_links) |i| {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const link = buf[0 .. std.Io.Dir.cwd().readLink(io, at, &buf) catch return at];
        const from = if (std.fs.path.isAbsolute(link)) "" else std.fs.path.dirname(at) orelse ".";
        at = try std.fmt.bufPrint(&bufs[i % 2], "{s}{s}{s}", .{ from, if (from.len > 0) "/" else "", link });
    }
    return error.SymLinkLoop;
}

const testing = std.testing;

fn expectText(dir: std.Io.Dir, name: []const u8, want: []const u8) !void {
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings(want, try dir.readFile(testing.io, name, &buf));
}

test "what a chain of links leads to is replaced, and the links stay" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "a/b");
    try tmp.dir.symLink(io, "b/second", "a/first", .{});
    try tmp.dir.symLink(io, "../../real", "a/b/second", .{});
    var path: [128]u8 = undefined;
    const first = try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/a/first", .{tmp.sub_path});
    // Even one that leads nowhere yet.
    for ([_][]const u8{ "one", "two" }) |text| {
        try file(io, first, text);
        try expectText(tmp.dir, "real", text);
    }
    var buf: [64]u8 = undefined;
    _ = try tmp.dir.readLink(io, "a/first", &buf);
    _ = try tmp.dir.readLink(io, "a/b/second", &buf);

    try tmp.dir.symLink(io, "round", "round", .{});
    const round = try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/round", .{tmp.sub_path});
    try testing.expectError(error.SymLinkLoop, file(io, round, "x"));
}

test "two that save at once both succeed, and leave one of the two" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/both", .{tmp.sub_path});
    const saver = struct {
        fn run(at: []const u8, text: []const u8, failures: *std.atomic.Value(u32)) void {
            for (0..100) |_| file(testing.io, at, text) catch {
                _ = failures.fetchAdd(1, .monotonic);
            };
        }
    }.run;
    var failures: std.atomic.Value(u32) = .init(0);
    var other: std.Thread = try .spawn(.{}, saver, .{ path, "aaaa", &failures });
    saver(path, "bbbb", &failures);
    other.join();
    try testing.expectEqual(0, failures.load(.monotonic));
    var read: [16]u8 = undefined;
    const left = try tmp.dir.readFile(io, "both", &read);
    try testing.expect(std.mem.eql(u8, left, "aaaa") or std.mem.eql(u8, left, "bbbb"));
}
