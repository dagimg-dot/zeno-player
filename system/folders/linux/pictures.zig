const std = @import("std");

/// The desktop's own pictures folder, whatever language it is named in.
pub fn folder(io: std.Io, a: std.mem.Allocator, home: []const u8, config: []const u8) error{OutOfMemory}![]const u8 {
    const file = try std.fs.path.join(a, &.{ config, "user-dirs.dirs" });
    const text = std.Io.Dir.cwd().readFileAlloc(io, file, a, .limited(64 << 10)) catch "";
    return try named(a, text, home) orelse std.fs.path.join(a, &.{ home, "Pictures" });
}

/// XDG_PICTURES_DIR is "$HOME/…" or a full path.
fn named(a: std.mem.Allocator, text: []const u8, home: []const u8) error{OutOfMemory}!?[]const u8 {
    var it = std.mem.tokenizeScalar(u8, text, '\n');
    while (it.next()) |line| {
        const quoted = std.mem.cutPrefix(u8, std.mem.trim(u8, line, " \t"), "XDG_PICTURES_DIR=") orelse continue;
        const value = std.mem.trim(u8, quoted, "\"");
        if (std.mem.cutPrefix(u8, value, "$HOME/")) |rest| return try std.fs.path.join(a, &.{ home, rest });
        return if (std.fs.path.isAbsolute(value)) value else null;
    }
    return null;
}

test "the pictures folder is the one the desktop names" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("/home/x/Bilder", (try named(a, "# note\nXDG_MUSIC_DIR=\"$HOME/M\"\nXDG_PICTURES_DIR=\"$HOME/Bilder\"\n", "/home/x")).?);
    try std.testing.expectEqualStrings("/data/pics", (try named(a, "XDG_PICTURES_DIR=\"/data/pics\"", "/home/x")).?);
    try std.testing.expectEqual(null, try named(a, "XDG_PICTURES_DIR=\"odd\"", "/home/x"));
    try std.testing.expectEqual(null, try named(a, "", "/home/x"));
}
