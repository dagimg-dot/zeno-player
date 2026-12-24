const std = @import("std");

const Playlist = @This();

gpa: std.mem.Allocator,
paths: std.ArrayList([:0]const u8) = .empty,
current: ?usize = null,
/// Where to go on once the file that was playing has been taken out.
gap: usize = 0,

pub fn init(gpa: std.mem.Allocator) Playlist {
    return .{ .gpa = gpa };
}

pub fn deinit(p: *Playlist) void {
    p.clear();
    p.paths.deinit(p.gpa);
}

pub fn clear(p: *Playlist) void {
    for (p.paths.items) |path| p.gpa.free(path);
    p.paths.clearRetainingCapacity();
    p.current = null;
    p.gap = 0;
}

pub fn append(p: *Playlist, paths: []const []const u8) error{OutOfMemory}!void {
    try p.paths.ensureUnusedCapacity(p.gpa, paths.len);
    const before = p.paths.items.len;
    errdefer {
        for (p.paths.items[before..]) |path| p.gpa.free(path);
        p.paths.shrinkRetainingCapacity(before);
    }
    for (paths) |path| p.paths.appendAssumeCapacity(try p.gpa.dupeSentinel(u8, path, 0));
}

pub fn remove(p: *Playlist, i: usize) void {
    p.gpa.free(p.paths.orderedRemove(i));
    const c = p.current orelse {
        if (i < p.gap) p.gap -= 1;
        return;
    };
    if (i == c) {
        p.current = null;
        p.gap = i;
    } else if (i < c) p.current = c - 1;
}

pub fn currentPath(p: *const Playlist) ?[:0]const u8 {
    return p.paths.items[p.current orelse return null];
}

pub fn next(p: *const Playlist) ?usize {
    const i = if (p.current) |c| c + 1 else p.gap;
    return if (i < p.paths.items.len) i else null;
}

pub fn previous(p: *const Playlist) ?usize {
    const c = p.current orelse p.gap;
    return if (c > 0) c - 1 else null;
}

test "the current file stays current while others come and go" {
    var p: Playlist = .init(std.testing.allocator);
    defer p.deinit();
    try p.append(&.{ "a", "b", "c" });
    p.current = 1;
    p.remove(0);
    try std.testing.expectEqualStrings("b", p.currentPath().?);
    p.remove(1);
    try std.testing.expectEqualStrings("b", p.currentPath().?);
    p.remove(0);
    try std.testing.expectEqual(null, p.current);
    try std.testing.expectEqual(null, p.currentPath());
}

test "taking out the file that plays goes on with the one after it" {
    var p: Playlist = .init(std.testing.allocator);
    defer p.deinit();
    try p.append(&.{ "a", "b", "c", "d" });
    p.current = 2;
    p.remove(2);
    try std.testing.expectEqual(2, p.next().?); // d
    try std.testing.expectEqual(1, p.previous().?); // b
    p.remove(0);
    try std.testing.expectEqualStrings("d", p.paths.items[p.next().?]);
    p.remove(1);
    try std.testing.expectEqual(null, p.next());
}

test "next and previous stop at the ends" {
    var p: Playlist = .init(std.testing.allocator);
    defer p.deinit();
    try std.testing.expectEqual(null, p.next());
    try p.append(&.{ "a", "b" });
    try std.testing.expectEqual(0, p.next().?);
    p.current = 0;
    try std.testing.expectEqual(null, p.previous());
    try std.testing.expectEqual(1, p.next().?);
    p.current = 1;
    try std.testing.expectEqual(null, p.next());
    try std.testing.expectEqual(0, p.previous().?);
}

test "a failed add leaves the list as it was" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, struct {
        fn run(gpa: std.mem.Allocator) !void {
            var p: Playlist = .init(gpa);
            defer p.deinit();
            try p.append(&.{"a"});
            p.append(&.{ "b", "c" }) catch |e| {
                try std.testing.expectEqual(1, p.paths.items.len);
                return e;
            };
        }
    }.run, .{});
}
