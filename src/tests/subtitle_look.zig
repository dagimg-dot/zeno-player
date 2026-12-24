const std = @import("std");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "choices in the subtitle settings reach mpv, and can be reset" {
    var f: Fixture = undefined;
    try f.init(1180, 900);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.settings_window.show(.subtitles);
    f.settings.settle(0.5);
    try expect(!f.settings.hasText("Reset look"));

    try f.settings.clickText("Serif");
    try f.settings.clickText("Box");
    try f.settings.clickText("Bold");
    try f.settings.clickText("Restyle ASS subtitles");
    f.settings.settle(0.5);
    try f.shootSettings("subtitle-settings");
    try f.expectOption("sub-font", "serif");
    try f.expectOption("sub-border-style", "background-box");
    try f.expectOption("sub-bold", "yes");
    try f.expectOption("sub-ass-override", "force");

    try f.settings.clickText("Reset look");
    try f.expectOption("sub-font", "sans-serif");
    try f.expectOption("sub-ass-override", "scale");
}

test "subtitles keep their place, and rise only when the controls cover it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.tracks.setStyle(.{ .position = 40, .size = 150 });
    // The controls are up.
    f.t.settle(0.5);
    try f.expectOption("sub-pos", "40.000000");
    try f.expectOption("sub-scale", "1.500000");
    f.state.tracks.setStyle(.default);
    f.t.settle(0.5);
    try f.expectOption("sub-pos", "83.000000");
}

test "a delay is for one file" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.t.typeText("...,");
    try expectEqual(2, f.player.subtitle_delay);
    try f.expectOption("sub-delay", "0.200000");
    f.state.queue.play(0);
    try expectEqual(0, f.player.subtitle_delay);
    try f.expectOption("sub-delay", "0.000000");
}
