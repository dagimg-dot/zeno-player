const std = @import("std");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "the picture settings reach mpv, and can be reset" {
    var f: Fixture = undefined;
    try f.init(1180, 760);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.t.typeText("i");
    f.settings.settle(0.5);
    try expect(!f.settings.hasText("Reset picture"));
    try f.settings.clickText("4:3");
    try f.settings.clickText("90°");
    try f.settings.clickText("Fill the window");
    // The sliders are 173 to 678 across, under their names.
    const zoom = f.settings.findText("Zoom").?;
    f.settings.click((173 + 678) / 2, zoom.y + zoom.h + 6 + 11);
    const contrast = f.settings.findText("Contrast").?;
    f.settings.click(676, contrast.y + contrast.h + 6 + 11);
    f.settings.settle(0.5);
    try f.shootSettings("picture-changed");
    try f.expectOption("video-aspect-override", "1.333333");
    try f.expectOption("video-rotate", "90");
    try f.expectOption("panscan", "1.000000");
    try f.expectOption("video-zoom", "1.000000");
    try f.expectOption("contrast", "100.000000");

    try f.settings.clickText("Reset picture");
    try expectEqual(@import("zeno-core").Adjustments.default, f.state.playback.adjustments);
    try f.expectOption("video-rotate", "0");
    try f.expectOption("video-zoom", "0.000000");
    try f.expectOption("contrast", "0.000000");
}

test "the next file stands upright but keeps the rest" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.state.playback.setAdjustments(.{ .turn = .left, .brightness = 20 });
    f.state.queue.next();
    try expectEqual(.none, f.state.playback.adjustments.turn);
    try expectEqual(20, f.state.playback.adjustments.brightness);
    try f.expectOption("video-rotate", "0");
    try f.expectOption("brightness", "20.000000");
}

test "a video wider than most screens is scaled the plain way, and the next one with care again" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.player.scale(.plain);
    try f.expectOption("dscale", "bilinear");
    try f.expectOption("correct-downscaling", "no");
    try f.watch();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    try f.wait(careful);
    try f.expectOption("scale", "lanczos");
    try f.expectOption("correct-downscaling", "yes");
}

fn careful(f: *Fixture) bool {
    return f.player.scaled == .careful;
}
