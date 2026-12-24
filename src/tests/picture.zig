const std = @import("std");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "the picture panel reaches mpv, and can be reset" {
    var f: Fixture = undefined;
    try f.init(1180, 760);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.t.typeText("i");
    f.t.settle(0.5);
    try expect(!f.t.hasText("Reset picture"));
    try f.t.clickText("4:3");
    try f.t.clickText("90°");
    try f.t.clickText("Fill the window");
    // The middle of the zoom's slider, under its name.
    const zoom = f.t.findText("Zoom").?;
    f.t.click(840 + 340 / 2, zoom.y + zoom.h + 6 + 11);
    const contrast = f.t.findText("Contrast").?;
    f.t.click(1180 - 20, contrast.y + contrast.h + 6 + 11);
    f.t.settle(0.5);
    try f.shoot("picture");
    try f.expectOption("video-aspect-override", "1.333333");
    try f.expectOption("video-rotate", "90");
    try f.expectOption("panscan", "1.000000");
    try f.expectOption("video-zoom", "1.000000");
    try f.expectOption("contrast", "100.000000");

    try f.t.clickText("Reset picture");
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
