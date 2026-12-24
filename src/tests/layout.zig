const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const Fixture = @import("Fixture.zig");
const controls_bar = @import("zeno-views").controls_bar;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// With all that the bar can have to show.
fn startFull(f: *Fixture, width: f32, height: f32) !void {
    try f.init(width, height);
    errdefer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();
    f.t.typeText("ccccc");
    f.state.timer.setPlan(.{ .minutes = 90 });
    f.state.timer.start();
    try f.expectOption("pause", "yes");
    f.player.drain();
}

test "nothing sticks out of the bar at any width" {
    var f: Fixture = undefined;
    try startFull(&f, 320, 400);
    defer f.deinit();
    var width: f32 = 320;
    while (width <= 940) : (width += 10) {
        f.t.resize(width, 400);
        f.t.settle(0.5);
        const bar = controls_bar.place(.{ .w = width, .h = 400 });
        var most: f32 = 0;
        for (f.t.ctx.nodes.items) |n| {
            const r = n.rect;
            const in_bar = r.y > bar.y and r.y + r.h < bar.y + bar.h and r.h <= 34;
            if (in_bar) most = @max(most, r.x + r.w);
        }
        errdefer std.debug.print("{d} wide: {d} past {d}\n", .{ width, most, bar.x + bar.w - 14 });
        // The last button always ends where the bar's room does.
        try std.testing.expectApproxEqAbs(bar.x + bar.w - 14, most, 1);
        if (width == 320 or width == 480 or width == 640 or width == 740 or width == 900) {
            var name: [16]u8 = undefined;
            try f.shoot(try std.fmt.bufPrint(&name, "bar-{d}", .{width}));
        }
    }
}

test "all of the right-click menu can be reached in a low window" {
    var f: Fixture = undefined;
    try startFull(&f, 640, 360);
    defer f.deinit();
    f.state.overlay.openContextMenu(.{ .x = 200, .y = 100 });
    f.t.settle(0.5);
    try f.shoot("low-menu");
    for (0..20) |_| f.t.scroll(260, 180, -48);
    f.t.settle(0.5);
    const quit = f.t.findText("Quit") orelse return error.OutOfSight;
    try expect(quit.y > 0 and quit.y + quit.h < 360);
    try f.t.clickText("Quit");
    try expect(f.screen.without_window.closed);
    try expect(!f.state.overlay.menuOpen());
}

fn expectScale(t: *const nanoui.ui.Tester) !void {
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .text => |text| if (std.mem.indexOfScalar(f32, &.{ 12, 13, 16 }, text.style.size) == null) {
            std.debug.print("\"{s}\" is {d}\n", .{ text.str, text.style.size });
            return error.AnotherSize;
        },
        else => {},
    };
}
