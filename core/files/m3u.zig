const std = @import("std");
const uri = @import("uri.zig");

pub fn parse(a: std.mem.Allocator, text: []const u8, dir: []const u8) error{OutOfMemory}![][]const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    const body = std.mem.cutPrefix(u8, text, "\u{FEFF}") orelse text;
    var it = std.mem.tokenizeAny(u8, body, "\r\n");
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        const whole = std.fs.path.isAbsolute(line) or uri.isLink(line);
        try out.append(a, if (try uri.filePath(a, line)) |path|
            path
        else if (whole) try a.dupe(u8, line) else try std.fs.path.resolve(a, &.{ dir, line }));
    }
    return out.toOwnedSlice(a);
}

pub fn write(out: *std.Io.Writer, paths: []const [:0]const u8) std.Io.Writer.Error!void {
    try out.writeAll("#EXTM3U\n");
    for (paths) |p| if (holds(p)) try out.print("{s}\n", .{p});
}

/// A name with a line break can't be written in this format.
pub fn holds(path: []const u8) bool {
    return std.mem.indexOfAny(u8, path, "\r\n") == null;
}

/// Whether it lists the pieces of one video (HLS), not files to be played
/// one by one.
pub fn isStream(text: []const u8) bool {
    return std.mem.indexOf(u8, text, "#EXT-X-TARGETDURATION") != null or std.mem.indexOf(u8, text, "#EXT-X-STREAM-INF") != null;
}

test "a written playlist reads back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try write(&w, &.{ "/v/a.mkv", "/v/b c.mkv", "/v/bad\nname.mkv" });
    const back = try parse(arena.allocator(), w.buffered(), "/elsewhere");
    try std.testing.expectEqualDeep(&[_][]const u8{ "/v/a.mkv", "/v/b c.mkv" }, back);
}

test "a link to a file in a playlist is that file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try parse(arena.allocator(), "file:///v/My%20Film.mkv\nhttps://example.com/a%20b.mkv\n", "/v");
    try std.testing.expectEqualDeep(&[_][]const u8{ "/v/My Film.mkv", "https://example.com/a%20b.mkv" }, got);
}

test "relative entries are found beside the playlist" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try parse(arena.allocator(), "\u{FEFF}#EXTM3U\r\n#EXTINF:5,One\r\none.mkv\r\n../two.mkv\r\n", "/v/lists");
    try std.testing.expectEqualDeep(&[_][]const u8{ "/v/lists/one.mkv", "/v/two.mkv" }, got);
}
