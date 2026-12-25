const std = @import("std");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const system = @import("zeno-system");
const theme = @import("zeno-ui").theme;
const expect = std.testing.expect;

test "choosing a theme recolours both windows" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.shoot("welcome");
    f.state.settings_window.show(.appearance);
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

test "the font is picked beside the themes, for both windows, and is kept" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.settings_window.show(.appearance);
    f.settings.settle(0.5);
    try f.pickInSettings("Lexend", "Hanken Grotesk");
    f.t.settle(0.3);
    for ([_]*const @TypeOf(f.t.ctx){ &f.t.ctx, &f.settings.ctx }) |c| try std.testing.expectEqualStrings("Hanken Grotesk", c.theme.font.?);
    const saved = system.settings.load(std.testing.io, folder.arena.allocator(), try folder.home());
    try std.testing.expectEqual(.hanken_grotesk, saved.settings.typeface);

    // A real window does this for itself.
    f.settings.theme = f.state.look.uiTheme();
    f.settings.settle(0.3);
    try f.shootSettings("themes-hanken");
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

test "a theme of one's own that can't be read is told of, with the line, and the others work" {
    var folder: Folder = .init();
    defer folder.deinit();
    const io = std.testing.io;
    try folder.tmp.dir.createDirPath(io, "themes");
    try folder.tmp.dir.writeFile(io, .{ .sub_path = "themes/mine.toml", .data = "[meta]\nname = \"Mine\"\n[colors.core]\nbackground = 'red'\n" });
    // Lighter than white, which it can only be on paper.
    try folder.tmp.dir.writeFile(io, .{ .sub_path = "themes/bright.toml", .data = "[meta]\nname = \"Bright\"\n[colors.core]\naccent = { name = \"#ffffff\", darker = 50 }\n" });
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.t.settle(0.5);
    try expect(f.t.containsText("Couldn't read the theme mine"));
    try expect(f.t.containsText("Line 4 of mine.toml"));
    try expect(f.state.look.themes.find("bright") != null);
}
