//! Positions are read anew for every change, so two windows open at once keep each other's.
const std = @import("std");
const core = @import("zeno-core");
const replace = @import("replace.zig");

const Positions = core.Positions;
const Session = core.session.Session;
const positions_file = "positions";
const session_file = "last.m3u8";

pub fn position(io: std.Io, gpa: std.mem.Allocator, dir: []const u8, path: []const u8) ?f64 {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const text = read(io, arena.allocator(), dir, positions_file) catch return null;
    const positions = Positions.parse(arena.allocator(), text) catch return null;
    return positions.find(path);
}

pub fn setPosition(io: std.Io, gpa: std.mem.Allocator, dir: []const u8, path: []const u8, seconds: ?f64) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    // Unread, all the others would be written over.
    var positions: Positions = try .parse(a, try read(io, a, dir, positions_file));
    if (seconds == null and positions.find(path) == null) return;
    try positions.set(a, path, seconds);
    var out: std.Io.Writer.Allocating = .init(a);
    try positions.write(&out.writer);
    try write(io, a, dir, positions_file, out.written());
}

pub fn session(io: std.Io, a: std.mem.Allocator, dir: []const u8) Session {
    return core.session.parse(a, read(io, a, dir, session_file) catch return .{}) catch .{};
}

pub fn saveSession(io: std.Io, gpa: std.mem.Allocator, dir: []const u8, paths: []const [:0]const u8, current: ?usize) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var out: std.Io.Writer.Allocating = .init(arena.allocator());
    try core.session.write(&out.writer, paths, current);
    try write(io, arena.allocator(), dir, session_file, out.written());
}

/// "" when there is no such file yet.
fn read(io: std.Io, a: std.mem.Allocator, dir: []const u8, name: []const u8) ![]const u8 {
    const path = try std.fs.path.join(a, &.{ dir, name });
    return std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(16 << 20)) catch |e| switch (e) {
        error.FileNotFound => "",
        else => e,
    };
}

fn write(io: std.Io, a: std.mem.Allocator, dir: []const u8, name: []const u8, text: []const u8) !void {
    try std.Io.Dir.cwd().createDirPath(io, dir);
    try replace.file(io, try std.fs.path.join(a, &.{ dir, name }), text);
}

const testing = std.testing;

test "a position is kept until it is forgotten, beside the others" {
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}/state", .{tmp.sub_path});
    try testing.expectEqual(null, position(io, gpa, dir, "/a.mkv"));
    try setPosition(io, gpa, dir, "/a.mkv", 100);
    try setPosition(io, gpa, dir, "/b.mkv", 200);
    try setPosition(io, gpa, dir, "/a.mkv", null);
    try testing.expectEqual(null, position(io, gpa, dir, "/a.mkv"));
    try testing.expectEqual(200, position(io, gpa, dir, "/b.mkv").?);
}

test "positions that can't be read now are not written over" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [128]u8 = undefined;
    const dir = try std.fmt.bufPrint(&buf, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    try setPosition(io, gpa, dir, "/a.mkv", 100);
    const file = try tmp.dir.openFile(io, positions_file, .{});
    defer file.close(io);
    try file.setPermissions(io, .fromMode(0));
    try testing.expectError(error.AccessDenied, setPosition(io, gpa, dir, "/b.mkv", 200));
    try file.setPermissions(io, .fromMode(0o644));
    try testing.expectEqual(100, position(io, gpa, dir, "/a.mkv").?);
}

test "the last playlist comes back" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const dir = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/state", .{tmp.sub_path});
    try testing.expectEqual(0, session(io, a, dir).paths.len);
    try saveSession(io, testing.allocator, dir, &.{ "/a.mkv", "/b.mkv" }, 1);
    const back = session(io, a, dir);
    try testing.expectEqual(2, back.paths.len);
    try testing.expectEqual(1, back.current.?);
}
