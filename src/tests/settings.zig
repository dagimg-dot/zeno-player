const std = @import("std");
const app = @import("zeno-app");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "each settings key opens its section, and again closes the window" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const w = &f.state.settings_window;
    f.t.typeText("i");
    try expect(w.open and w.section == .picture);
    // Two frames: the first only learns how wide the sliders are.
    f.settings.frame();
    f.settings.frame();
    try expect(f.settings.hasText("Brightness"));
    try f.shootSettings("picture-settings");

    // From either window, and straight from one section to the next.
    f.settings.typeText("?");
    try expect(w.open and w.section == .shortcuts);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Full screen") and f.settings.hasText("Shift L"));
    try f.shootSettings("shortcuts");
    f.t.typeText("?");
    try expect(!w.open);

    // Where it was left.
    f.t.key(.f5);
    try expect(w.open and w.section == .shortcuts);
    f.settings.settle(0.3);
    try f.settings.clickText("Themes");
    try expectEqual(.themes, w.section);
    f.settings.key(.escape);
    try expect(!w.open);
}

test "the player's keys work in the settings window, and its Escape leaves the player alone" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.playlist = true;
    f.state.settings_window.show(.subtitles);
    f.settings.typeText(" .");
    try expectEqual(1, f.player.subtitle_delay);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.paused;
        }
    }.done);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("0.1 s"));
    f.settings.key(.escape);
    try expect(f.state.overlay.playlist);
}

test "the lock closes the settings, and keeps them closed" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.settings_window.show(.picture);
    app.Command.lock.run(&f.state);
    try expect(!f.state.settings_window.open);
    f.t.typeText("u");
    try expect(!f.state.settings_window.open);
}

test "every section fits the smallest settings window" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.settings.resize(460, 320);
    for (std.enums.values(app.SettingsWindow.Section)) |section| {
        f.state.settings_window.section = section;
        f.settings.settle(0.3);
        for (f.settings.ctx.nodes.items) |n| switch (n.content) {
            .text, .icon, .image => try expect(n.rect.x >= 0 and n.rect.x + n.rect.w <= 460),
            else => {},
        };
    }
}
