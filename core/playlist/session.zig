const std = @import("std");
const m3u = @import("../files/m3u.zig");

const note = "#ZENO-PLAYING:";

pub const Session = struct {
    paths: []const []const u8 = &.{},
    current: ?usize = null,
};

pub fn write(out: *std.Io.Writer, paths: []const [:0]const u8, current: ?usize) std.Io.Writer.Error!void {
    if (current) |i| try out.print(note ++ "{s}\n", .{paths[i]});
    try m3u.write(out, paths);
}

pub fn parse(a: std.mem.Allocator, text: []const u8) error{OutOfMemory}!Session {
    const paths = try m3u.parse(a, text, "/");
    const line = std.mem.sliceTo(text, '\n');
    const playing = std.mem.cutPrefix(u8, line, note) orelse return .{ .paths = paths };
    return .{ .paths = paths, .current = for (paths, 0..) |path, i| {
        if (std.mem.eql(u8, path, playing)) break i;
    } else null };
}

test "a session comes back with what was playing" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try write(&w, &.{ "/v/x\ny.mkv", "/v/a.mkv", "/v/b.mkv" }, 2);
    const back = try parse(a, w.buffered());
    try std.testing.expectEqual(2, back.paths.len);
    try std.testing.expectEqualStrings("/v/b.mkv", back.paths[back.current.?]);
    try std.testing.expectEqual(null, (try parse(a, "#EXTM3U\n/v/a.mkv\n")).current);
    try std.testing.expectEqual(0, (try parse(a, "")).paths.len);
}
