const std = @import("std");
const LinkNames = @import("../files/LinkNames.zig");
const m3u = @import("../files/m3u.zig");

const note = "#ZENO-PLAYING:";

pub const Session = struct {
    paths: []const []const u8 = &.{},
    names: []const m3u.Name = &.{},
    current: ?usize = null,
};

pub fn write(out: *std.Io.Writer, paths: []const [:0]const u8, names: *const LinkNames, current: ?usize) std.Io.Writer.Error!void {
    if (current) |i| if (m3u.holds(paths[i])) {
        var at: usize = 0;
        for (paths[0..i]) |path| at += @intFromBool(m3u.holds(path));
        try out.print(note ++ "{d}\n", .{at});
    };
    try m3u.write(out, paths, names);
}

pub fn parse(a: std.mem.Allocator, text: []const u8) error{OutOfMemory}!Session {
    const list = try m3u.parse(a, text, "/");
    var s: Session = .{ .paths = list.paths, .names = list.names };
    const line = std.mem.sliceTo(text, '\n');
    const playing = std.mem.cutPrefix(u8, line, note) orelse return s;
    if (std.fmt.parseInt(usize, playing, 10)) |i| {
        if (i < s.paths.len) s.current = i;
        return s;
    } else |_| {}
    // It was the path, before a file could be in the list twice.
    s.current = for (s.paths, 0..) |path, i| {
        if (std.mem.eql(u8, path, playing)) break i;
    } else null;
    return s;
}

test "a session comes back with what was playing" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    const names: LinkNames = .init(std.testing.allocator);
    try write(&w, &.{ "/v/x\ny.mkv", "/v/a.mkv", "/v/b.mkv", "/v/a.mkv" }, &names, 3);
    const back = try parse(a, w.buffered());
    try std.testing.expectEqual(3, back.paths.len);
    try std.testing.expectEqual(2, back.current.?);
    w.end = 0;
    try write(&w, &.{ "/v/x\ny.mkv", "/v/a.mkv" }, &names, 0);
    try std.testing.expectEqual(null, (try parse(a, w.buffered())).current);
    try std.testing.expectEqual(1, (try parse(a, "#ZENO-PLAYING:/v/b.mkv\n/v/a.mkv\n/v/b.mkv\n")).current.?);
    try std.testing.expectEqual(null, (try parse(a, "#ZENO-PLAYING:7\n/v/a.mkv\n")).current);
    try std.testing.expectEqual(null, (try parse(a, "#EXTM3U\n/v/a.mkv\n")).current);
    try std.testing.expectEqual(0, (try parse(a, "")).paths.len);
}
