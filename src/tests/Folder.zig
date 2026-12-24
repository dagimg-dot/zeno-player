const std = @import("std");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");

/// A folder of files that is gone after the test.
const Folder = @This();

tmp: std.testing.TmpDir,
arena: std.heap.ArenaAllocator,

pub fn init() Folder {
    return .{ .tmp = std.testing.tmpDir(.{}), .arena = .init(std.testing.allocator) };
}

pub fn deinit(d: *Folder) void {
    d.arena.deinit();
    d.tmp.cleanup();
}

pub fn path(d: *Folder, name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(d.arena.allocator(), ".zig-cache/tmp/{s}/{s}", .{ d.tmp.sub_path, name });
}

pub fn copy(d: *Folder, from: []const u8, name: []const u8) ![]const u8 {
    try std.Io.Dir.cwd().copyFile(from, d.tmp.dir, name, std.testing.io, .{});
    return d.path(name);
}

/// Copies of the clip under these names, as another app drops them.
pub fn links(d: *Folder, names: []const []const u8) ![]const []const u8 {
    const a = d.arena.allocator();
    const cwd = try std.process.currentPathAlloc(std.testing.io, a);
    const out = try a.alloc([]const u8, names.len);
    for (names, out) |name, *link| link.* = try std.fmt.allocPrint(a, "file://{s}/{s}", .{ cwd, try d.copy(Fixture.clip, name) });
    return out;
}

/// As the system's own, for an app that remembers.
pub fn home(d: *Folder) !system.Folders {
    return .{
        .settings = try d.path("settings"),
        .themes = try d.path("themes"),
        .state = try d.path("state"),
        .pictures = try d.path("Pictures/Zeno"),
    };
}
