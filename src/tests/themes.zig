const std = @import("std");
const Fixture = @import("Fixture.zig");
const theme = @import("zeno-ui").theme;
const expect = std.testing.expect;

test "choosing a theme recolours both windows" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.shoot("welcome");
    f.state.settings_window.show(.themes);
    f.settings.settle(0.5);
    try f.settings.clickText("Dracula");
    f.settings.settle(0.3);
    f.t.settle(0.3);
    try std.testing.expectEqualStrings("dracula", f.state.memory.settings.dark_theme.slice());
    const want = theme.colors(f.state.look.themes.find("dracula").?).text;
    try std.testing.expectEqual(want, f.t.ctx.theme.text);
    try std.testing.expectEqual(want, f.settings.ctx.theme.text);
    try f.shootSettings("themes");

    try f.settings.clickText("Light");
    f.settings.settle(0.3);
    f.t.settle(0.3);
    try expect(!f.t.ctx.theme.dark);
    try expect(!f.settings.hasText("Dracula") and f.settings.hasText("Graphite Light"));
    try std.testing.expectEqualStrings("dracula", f.state.memory.settings.dark_theme.slice());
    try f.shootSettings("themes-light");
}

test "every size of window keeps its controls inside it" {
    for ([_][2]f32{ .{ 320, 180 }, .{ 480, 270 }, .{ 700, 400 }, .{ 1920, 1080 } }) |size| {
        var f: Fixture = undefined;
        try f.init(size[0], size[1]);
        defer f.deinit();
        f.state.queue.open(&.{Fixture.clip}, .replace);
        try f.wait(Fixture.opened);
        f.state.overlay.toggleTrackMenu(.subtitle);
        f.t.settle(0.5);
        for (f.t.ctx.nodes.items) |n| switch (n.content) {
            .text, .icon, .image => try expect(n.rect.x >= 0 and n.rect.x + n.rect.w <= size[0] - 8),
            else => {},
        };
        var name: [32]u8 = undefined;
        try f.shoot(try std.fmt.bufPrint(&name, "size-{d}", .{size[0]}));
    }
}
