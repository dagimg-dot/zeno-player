const std = @import("std");
const uri = @import("uri.zig");
const LinkNames = @import("LinkNames.zig");

const info = "#EXTINF:";

pub const List = struct {
    paths: []const []const u8 = &.{},
    /// What it says some of its links are called.
    names: []const Name = &.{},
};

pub const Name = struct { link: []const u8, name: []const u8 };

/// `a` is an arena's.
pub fn parse(a: std.mem.Allocator, text: []const u8, dir: []const u8) error{OutOfMemory}!List {
    var paths: std.ArrayList([]const u8) = .empty;
    var names: std.ArrayList(Name) = .empty;
    // The line before a link is about it.
    var name: []const u8 = "";
    const body = std.mem.cutPrefix(u8, text, "\u{FEFF}") orelse text;
    var it = std.mem.tokenizeAny(u8, body, "\r\n");
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (std.mem.cutPrefix(u8, line, info)) |about| name = nameIn(about);
        if (line.len == 0 or line[0] == '#') continue;
        defer name = "";
        const whole = std.fs.path.isAbsolute(line) or uri.isLink(line);
        const path = if (try uri.filePath(a, line)) |path|
            path
        else if (whole) try a.dupe(u8, line) else try std.fs.path.resolve(a, &.{ dir, line });
        try paths.append(a, path);
        if (name.len > 0 and uri.isLink(path)) try names.append(a, .{ .link = path, .name = try a.dupe(u8, name) });
    }
    return .{ .paths = paths.items, .names = names.items };
}

/// What follows the length and, in quotes, what lists of channels add.
fn nameIn(about: []const u8) []const u8 {
    var quoted = false;
    for (about, 0..) |ch, i| switch (ch) {
        '"' => quoted = !quoted,
        ',' => if (!quoted) return std.mem.trim(u8, about[i + 1 ..], " \t"),
        else => {},
    };
    return "";
}

pub fn write(out: *std.Io.Writer, paths: []const [:0]const u8, names: *const LinkNames) std.Io.Writer.Error!void {
    try out.writeAll("#EXTM3U\n");
    for (paths) |p| if (holds(p)) {
        if (names.told(p)) |name| try out.print(info ++ "-1,{s}\n", .{name});
        try out.print("{s}\n", .{p});
    };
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
    try write(&w, &.{ "/v/a.mkv", "/v/b c.mkv", "/v/bad\nname.mkv" }, &.init(std.testing.allocator));
    const back = try parse(arena.allocator(), w.buffered(), "/elsewhere");
    try std.testing.expectEqualDeep(List{ .paths = &.{ "/v/a.mkv", "/v/b c.mkv" } }, back);
}

test "a link to a file in a playlist is that file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try parse(arena.allocator(), "file:///v/My%20Film.mkv\nhttps://example.com/a%20b.mkv\n", "/v");
    try std.testing.expectEqualDeep(List{ .paths = &.{ "/v/My Film.mkv", "https://example.com/a%20b.mkv" } }, got);
}

test "links keep their names in a playlist" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const page = "https://example.com/watch?v=1";
    var known: LinkNames = .init(std.testing.allocator);
    defer known.deinit();
    _ = try known.learn(page, "Bread, and how to bake it");
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try write(&w, &.{ "/v/a.mkv", page, "https://example.com/2" }, &known);
    const back = try parse(arena.allocator(), w.buffered(), "/v");
    try std.testing.expectEqual(3, back.paths.len);
    try std.testing.expectEqualDeep(&[_]Name{.{ .link = page, .name = "Bread, and how to bake it" }}, back.names);
}

test "channels are called as their list says, and files as they are" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try parse(arena.allocator(),
        \\#EXTM3U
        \\#EXTINF:-1 tvg-id="1" group-title="News, sport",Channel One
        \\#EXTVLCOPT:network-caching=1000
        \\http://example.com/1.ts
        \\http://example.com/2.ts
        \\#EXTINF:120,A film
        \\film.mkv
        \\#EXTINF:5
        \\http://example.com/3.ts
    , "/v");
    try std.testing.expectEqual(4, got.paths.len);
    try std.testing.expectEqualDeep(&[_]Name{.{ .link = "http://example.com/1.ts", .name = "Channel One" }}, got.names);
}

test "relative entries are found beside the playlist" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try parse(arena.allocator(), "\u{FEFF}#EXTM3U\r\n#EXTINF:5,One\r\none.mkv\r\n../two.mkv\r\n", "/v/lists");
    try std.testing.expectEqualDeep(List{ .paths = &.{ "/v/lists/one.mkv", "/v/two.mkv" } }, got);
}
