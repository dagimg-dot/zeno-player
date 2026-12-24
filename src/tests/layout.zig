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
