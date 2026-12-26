const std = @import("std");

pub fn isLink(path: []const u8) bool {
    return std.mem.indexOf(u8, path, "://") != null;
}

/// Of the links mpv knows, those that lead to another computer. The rest reach
/// into this one, which is not for whoever made a link to say.
const remote_schemes = [_][]const u8{ "http", "https", "ftp", "ftps", "rtmp", "rtmps", "rtsp", "rtsps", "rtp", "srt", "udp", "mms", "mmsh" };

pub fn isRemote(link: []const u8) bool {
    const scheme = link[0 .. std.mem.indexOf(u8, link, "://") orelse return false];
    return for (remote_schemes) |one| {
        if (std.ascii.eqlIgnoreCase(scheme, one)) break true;
    } else false;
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

/// The link to the file at `path`, any bytes in it encoded.
pub fn writeFileLink(w: *std.Io.Writer, path: []const u8) std.Io.Writer.Error!void {
    try w.writeAll("file://");
    try writeEncoded(w, path);
}

/// As a link has it, or the link to the file at `path`.
pub fn writeLink(w: *std.Io.Writer, path: []const u8) std.Io.Writer.Error!void {
    if (!isLink(path)) return writeFileLink(w, path);
    try std.Uri.Component.percentEncode(w, path, std.ascii.isGraphical);
}

/// `text` as part of a link, any bytes with a meaning there encoded.
pub fn writeEncoded(w: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    try std.Uri.Component.percentEncode(w, text, isPlain);
}

fn isPlain(ch: u8) bool {
    return switch (ch) {
        'A'...'Z', 'a'...'z', '0'...'9', '-', '.', '_', '~', '/' => true,
        else => false,
    };
}

test "a path becomes a link that leads back to it" {
    const a = std.testing.allocator;
    const path = "/v/My Film #1 100% \u{12A0}\xff.mkv";
    var buf: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try writeFileLink(&w, path);
    try std.testing.expectEqualStrings("file:///v/My%20Film%20%231%20100%25%20%E1%8A%A0%FF.mkv", w.buffered());
    const back = (try filePath(a, w.buffered())).?;
    defer a.free(back);
    try std.testing.expectEqualStrings(path, back);
}

test "a link stays the link it is, in letters any program takes" {
    var buf: [128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try writeLink(&w, "https://example.com/a%20b.mkv?x=1#t");
    try writeLink(&w, "/v/a b.mkv");
    try std.testing.expectEqualStrings("https://example.com/a%20b.mkv?x=1#tfile:///v/a%20b.mkv", w.buffered());
    w.end = 0;
    try writeLink(&w, "https://example.com/\u{12A0} b");
    try std.testing.expectEqualStrings("https://example.com/%E1%8A%A0%20b", w.buffered());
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

test "only links to other computers are remote" {
    for ([_][]const u8{ "https://example.com/a.mkv", "HTTP://example.com", "rtsp://camera/1" }) |link| try std.testing.expect(isRemote(link));
    for ([_][]const u8{ "file:///v/a.mkv", "edl:///v/a.mkv", "/v/http://a", "javascript:alert(1)", "example.com", "" }) |link| try std.testing.expect(!isRemote(link));
}

test "links that aren't files here are refused" {
    const a = std.testing.allocator;
    for ([_][]const u8{ "https://example.com/a.mkv", "file://", "file:relative", "file:///a%00b", "" }) |link|
        try std.testing.expectEqual(null, try filePath(a, link));
}
