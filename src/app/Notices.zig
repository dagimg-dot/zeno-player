const std = @import("std");
const Message = @import("Message.zig");
const Screen = @import("zeno-screen").Screen;

const Notices = @This();

/// Something went wrong. Its time runs from the frame that first shows it.
pub const Warning = struct {
    id: u32,
    title: []const u8,
    detail: []const u8,
    /// 0 for one that stays until it is closed.
    seconds: f32,
    until: ?f64 = null,
    /// On its way out.
    closed: bool = false,

    /// Seconds it still has to show at `now`, or null when it stays.
    pub fn left(w: *Warning, now: f64) ?f64 {
        if (w.seconds == 0) return null;
        if (w.until == null) w.until = now + w.seconds;
        return @max(0, w.until.? - now);
    }
};

gpa: std.mem.Allocator,
screen: *Screen,
message: Message = .{},
/// The oldest first.
warnings: std.ArrayList(Warning) = .empty,
last_id: u32 = 0,

pub fn init(gpa: std.mem.Allocator, screen: *Screen) Notices {
    return .{ .gpa = gpa, .screen = screen };
}

pub fn deinit(n: *Notices) void {
    for (n.warnings.items) |w| n.free(w);
    n.warnings.deinit(n.gpa);
}

pub fn say(n: *Notices, comptime fmt: []const u8, args: anytype) void {
    n.message.set(fmt, args);
    n.screen.redrawAll();
}

pub fn warn(n: *Notices, title: []const u8, detail: []const u8) void {
    n.push(title, detail, 5);
}

/// For news to someone who may be away: it stays until it is closed.
pub fn warnUntilSeen(n: *Notices, title: []const u8, detail: []const u8) void {
    n.push(title, detail, 0);
}

fn push(n: *Notices, title: []const u8, detail: []const u8, seconds: f32) void {
    n.add(title, detail, seconds) catch std.log.warn("{s}: {s}", .{ title, detail });
    n.screen.redraw();
}

fn add(n: *Notices, title: []const u8, detail: []const u8, seconds: f32) !void {
    try n.warnings.ensureUnusedCapacity(n.gpa, 1);
    const own_title = try n.gpa.dupe(u8, title);
    errdefer n.gpa.free(own_title);
    const own_detail = try n.gpa.dupe(u8, detail);
    n.last_id += 1;
    n.warnings.appendAssumeCapacity(.{ .id = n.last_id, .title = own_title, .detail = own_detail, .seconds = seconds });
}

/// Once nothing drawn has its words any more.
pub fn forget(n: *Notices, i: usize) void {
    n.free(n.warnings.orderedRemove(i));
}

fn free(n: *Notices, w: Warning) void {
    n.gpa.free(w.title);
    n.gpa.free(w.detail);
}

test "a warning stays for its time, or until it is closed" {
    var screen: Screen = .{};
    var n: Notices = .init(std.testing.allocator, &screen);
    defer n.deinit();
    n.warn("Couldn't save the picture", "NoSpaceLeft");
    n.warnUntilSeen("The computer couldn't sleep", "");
    try std.testing.expectEqual(5, n.warnings.items[0].left(100));
    try std.testing.expectEqual(0, n.warnings.items[0].left(106));
    try std.testing.expectEqual(null, n.warnings.items[1].left(100));
    n.forget(0);
    try std.testing.expectEqualStrings("The computer couldn't sleep", n.warnings.items[0].title);
}
