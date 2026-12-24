const std = @import("std");

/// The graphics cards the video can be drawn with, by the files they are
/// reached through, the best first. The compositor's own comes before the
/// rest: only what is drawn there is sure to be shown without a copy.
const RenderNodes = @This();

const most = 8;

paths: [most][64]u8 = undefined,
count: usize = 0,

/// `root` is the folder that holds `sys` and `dev`; `main_device` is the
/// compositor's card, by the number the kernel gives it.
pub fn find(io: std.Io, root: std.Io.Dir, main_device: ?u64) RenderNodes {
    var nodes: RenderNodes = .{};
    if (main_device) |device| {
        var buf: [64]u8 = undefined;
        const folder = std.mem.print(&buf, "sys/dev/char/{d}:{d}/device/drm", .{ major(device), minor(device) }) catch unreachable;
        nodes.addFrom(io, root, folder);
    }
    nodes.addFrom(io, root, "dev/dri");
    return nodes;
}

pub fn only(path: []const u8) RenderNodes {
    var nodes: RenderNodes = .{};
    nodes.add("{s}", .{path});
    return nodes;
}

pub fn at(n: *const RenderNodes, i: usize) [:0]const u8 {
    return std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&n.paths[i])), 0);
}

fn addFrom(n: *RenderNodes, io: std.Io, root: std.Io.Dir, folder: []const u8) void {
    var dir = root.openDir(io, folder, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var numbers: [most]u32 = undefined;
    var found: usize = 0;
    var entries = dir.iterate();
    while (entries.next(io) catch null) |entry| {
        if (found == most) break;
        const name = std.mem.cutPrefix(u8, entry.name, "renderD") orelse continue;
        numbers[found] = std.fmt.parseInt(u32, name, 10) catch continue;
        found += 1;
    }
    std.mem.sort(u32, numbers[0..found], {}, std.sort.asc(u32));
    for (numbers[0..found]) |number| n.add("/dev/dri/renderD{d}", .{number});
}

fn add(n: *RenderNodes, comptime fmt: []const u8, args: anytype) void {
    if (n.count == most) return;
    const path = std.fmt.bufPrintSentinel(&n.paths[n.count], fmt, args, 0) catch return;
    for (0..n.count) |i| if (std.mem.eql(u8, n.at(i), path)) return;
    n.count += 1;
}

/// As the C library's own: the two halves of a device's number are split up.
fn major(device: u64) u64 {
    return (device >> 8 & 0xfff) | (device >> 32 & 0xffff_f000);
}

fn minor(device: u64) u64 {
    return (device & 0xff) | (device >> 12 & 0xffff_ff00);
}

fn expectNodes(nodes: RenderNodes, want: []const []const u8) !void {
    try std.testing.expectEqual(want.len, nodes.count);
    for (want, 0..) |path, i| try std.testing.expectEqualStrings(path, nodes.at(i));
}

test "the card the desktop runs on comes first, then the others in turn" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    for ([_][]const u8{
        "dev/dri/card0",                       "dev/dri/card1",
        "dev/dri/renderD129",                  "dev/dri/renderD128",
        "sys/dev/char/226:1/device/drm/card1", "sys/dev/char/226:1/device/drm/renderD129",
        "sys/dev/char/226:2/device/drm/card2",
    }) |path| try tmp.dir.createDirPath(io, path);

    const first = "/dev/dri/renderD128";
    const second = "/dev/dri/renderD129";
    try expectNodes(find(io, tmp.dir, 226 << 8 | 1), &.{ second, first });
    try expectNodes(find(io, tmp.dir, null), &.{ first, second });
    // A card that only shows pictures, as on Apple's machines, and one that is gone.
    try expectNodes(find(io, tmp.dir, 226 << 8 | 2), &.{ first, second });
    try expectNodes(find(io, tmp.dir, 226 << 8 | 9), &.{ first, second });
}

test "without a card there are none, and one that was asked for is the only one" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try expectNodes(find(std.testing.io, tmp.dir, 226 << 8), &.{});
    try expectNodes(only("/dev/dri/renderD130"), &.{"/dev/dri/renderD130"});
}

test "a device's number is split as the kernel does" {
    try std.testing.expectEqual(226, major(226 << 8 | 128));
    try std.testing.expectEqual(128, minor(226 << 8 | 128));
    try std.testing.expectEqual(300, minor(1 << 20 | 226 << 8 | 44));
}
