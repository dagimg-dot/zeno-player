const std = @import("std");
const media = @import("../files/media.zig");

const Positions = @This();

/// Older ones than this many are let go.
pub const most = 1000;

pub const Entry = struct { path: []const u8, seconds: f64 };

entries: std.ArrayList(Entry) = .empty,

pub fn parse(a: std.mem.Allocator, text: []const u8) error{OutOfMemory}!Positions {
    var p: Positions = .{};
    var it = std.mem.tokenizeScalar(u8, text, '\n');
    while (it.next()) |line| {
        const seconds, const path = std.mem.cutScalar(u8, line, ' ') orelse continue;
        const value = std.fmt.parseFloat(f64, seconds) catch continue;
        if (path.len == 0 or !std.math.isFinite(value) or value < 0) continue;
        try p.entries.append(a, .{ .path = path, .seconds = value });
    }
    return p;
}

pub fn write(p: *const Positions, out: *std.Io.Writer) std.Io.Writer.Error!void {
    for (p.entries.items) |e| try out.print("{d:.1} {s}\n", .{ e.seconds, e.path });
}

pub fn find(p: *const Positions, path: []const u8) ?f64 {
    for (p.entries.items) |e| if (std.mem.eql(u8, e.path, path)) return e.seconds;
    return null;
}

pub fn set(p: *Positions, a: std.mem.Allocator, path: []const u8, seconds: ?f64) error{OutOfMemory}!void {
    for (p.entries.items, 0..) |e, i| if (std.mem.eql(u8, e.path, path)) {
        _ = p.entries.orderedRemove(i);
        break;
    };
    // A name with a line break can't be written in this format.
    if (std.mem.indexOfScalar(u8, path, '\n') != null) return;
    try p.entries.append(a, .{ .path = path, .seconds = seconds orelse return });
    if (p.entries.items.len > most) _ = p.entries.orderedRemove(0);
}

/// Whether a file left at `time` should go on from there: not from its first
/// moments or its credits, nor for clips and songs, which are played whole.
pub fn worthKeeping(kind: media.Kind, time: f64, duration: f64) bool {
    const shortest: f64 = if (kind == .audio) 20 * 60 else 2 * 60;
    return duration >= shortest and time >= 10 and duration - time > @max(15, duration * 0.04);
}

test "positions round-trip, spaces and all, and the latest goes last" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var p: Positions = .{};
    try p.set(a, "/v/My Film.mkv", 61.25);
    try p.set(a, "/v/b.mkv", 5);
    try p.set(a, "/v/My Film.mkv", 90);
    try p.set(a, "/v/bad\nname.mkv", 9);
    var buf: [256]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try p.write(&w);
    try std.testing.expectEqualStrings("5.0 /v/b.mkv\n90.0 /v/My Film.mkv\n", w.buffered());
    var back = try parse(a, w.buffered());
    try std.testing.expectEqual(90, back.find("/v/My Film.mkv").?);
    try back.set(a, "/v/My Film.mkv", null);
    try std.testing.expectEqual(null, back.find("/v/My Film.mkv"));
}

test "damaged lines are passed over" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const p = try parse(arena.allocator(), "nonsense\n-4 /a\nnan /b\n12\n7 \n30.5 /c\n");
    try std.testing.expectEqual(1, p.entries.items.len);
    try std.testing.expectEqual(30.5, p.find("/c").?);
}

test "the oldest is let go when there are too many" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var p: Positions = .{};
    for (0..most + 1) |i| try p.set(a, try std.fmt.allocPrint(a, "/{d}", .{i}), 1);
    try std.testing.expectEqual(most, p.entries.items.len);
    try std.testing.expectEqual(null, p.find("/0"));
}

test "only the middle of something long is worth keeping" {
    const film = 2 * 3600;
    try std.testing.expect(worthKeeping(.video, 1800, film));
    try std.testing.expect(!worthKeeping(.video, 4, film));
    try std.testing.expect(!worthKeeping(.video, film - 200, film));
    try std.testing.expect(!worthKeeping(.video, 40, 90));
    try std.testing.expect(!worthKeeping(.audio, 100, 240));
    try std.testing.expect(worthKeeping(.audio, 1000, 3600));
    try std.testing.expect(!worthKeeping(.video, 0, 0));
}
