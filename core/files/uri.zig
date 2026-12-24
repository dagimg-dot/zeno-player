const std = @import("std");

pub fn isLink(path: []const u8) bool {
    return std.mem.indexOf(u8, path, "://") != null;
}

pub const Lines = struct {
    it: std.mem.TokenIterator(u8, .any),

    pub fn next(l: *Lines) ?[]const u8 {
        while (l.it.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\x00");
            if (line.len > 0 and line[0] != '#') return line;
        }
        return null;
    }
};

pub fn lines(text: []const u8) Lines {
    return .{ .it = std.mem.tokenizeAny(u8, text, "\r\n") };
}

pub fn filePath(a: std.mem.Allocator, link: []const u8) error{OutOfMemory}!?[]u8 {
    const rest = std.mem.cutPrefix(u8, link, "file:") orelse return null;
    // file:///path, file://localhost/path or file:/path
    const encoded = if (std.mem.cutPrefix(u8, rest, "//")) |after|
        after[std.mem.indexOfScalar(u8, after, '/') orelse return null ..]
    else
        rest;
    if (encoded.len == 0 or encoded[0] != '/') return null;
    const path = try a.dupe(u8, encoded);
    const decoded = std.Uri.percentDecodeInPlace(path);
    if (std.mem.indexOfScalar(u8, decoded, 0) != null) {
        a.free(path);
        return null;
    }
    if (decoded.len == path.len) return path;
    defer a.free(path);
    return try a.dupe(u8, decoded);
}

test "a list's comments and blank lines are skipped" {
    var it = lines("# from Files\r\nfile:///a.mkv\r\n\r\nfile:///b.mkv\r\n");
    try std.testing.expectEqualStrings("file:///a.mkv", it.next().?);
    try std.testing.expectEqualStrings("file:///b.mkv", it.next().?);
    try std.testing.expectEqual(null, it.next());
}

test "a file link becomes its path, spaces and other scripts decoded" {
    const a = std.testing.allocator;
    const cases = [_][2][]const u8{
        .{ "file:///v/My%20Film%20%231.mkv", "/v/My Film #1.mkv" },
        .{ "file://localhost/v/a.mkv", "/v/a.mkv" },
        .{ "file:/v/a.mkv", "/v/a.mkv" },
        .{ "file:///v/%E1%8A%A0.mkv", "/v/\u{12A0}.mkv" },
    };
    for (cases) |case| {
        const path = (try filePath(a, case[0])).?;
        defer a.free(path);
        try std.testing.expectEqualStrings(case[1], path);
    }
}

test "links that aren't files here are refused" {
    const a = std.testing.allocator;
    for ([_][]const u8{ "https://example.com/a.mkv", "file://", "file:relative", "file:///a%00b", "" }) |link|
        try std.testing.expectEqual(null, try filePath(a, link));
}
