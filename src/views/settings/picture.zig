const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");

const Adjustments = core.Adjustments;
const name = app.Setting.label;

pub fn draw(p: Page) void {
    var a = p.s.playback.adjustments;
    {
        var g = p.group("Frame");
        defer g.end();
        g.choice(name(.shape), Adjustments.Shape, &a.shape, &.{ "Original", "16:9", "4:3", "2.39:1" });
        g.choice(name(.turn), Adjustments.Turn, &a.turn, &.{ "0°", "90°", "180°", "270°" });
        g.toggle(name(.fill), "", &a.fill);
        g.range(name(.zoom), &a.zoom, 100, Adjustments.max_zoom, "%");
    }
    {
        var g = p.group("Colour");
        defer g.end();
        g.range(name(.brightness), &a.brightness, -100, 100, "");
        g.range(name(.contrast), &a.contrast, -100, 100, "");
        g.range(name(.saturation), &a.saturation, -100, 100, "");
    }
    if (!std.meta.eql(a, p.s.playback.adjustments)) p.s.playback.setAdjustments(a);
}

pub fn drawHeader(p: Page) void {
    if (std.meta.eql(p.s.playback.adjustments, Adjustments.default)) return;
    if (zeno_ui.controls.smallButton(p.c, p.k, "Reset picture")) p.s.playback.setAdjustments(.default);
}
