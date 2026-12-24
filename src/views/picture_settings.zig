const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const panel = @import("panel.zig");

const ui = nanoui.ui;
const fields = zeno_ui.fields;
const Adjustments = core.Adjustments;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    panel.header(c, s, k, "Picture");
    const rows = panel.beginFields(c);
    defer rows.end();

    var a = s.playback.adjustments;
    fields.choice(c, k, "Shape", Adjustments.Shape, &a.shape, &.{ "Own", "16:9", "4:3", "2.39:1" });
    fields.choice(c, k, "Turn", Adjustments.Turn, &a.turn, &.{ "0°", "90°", "180°", "270°" });
    fields.toggle(c, k, "Fill the window", &a.fill);
    fields.range(c, k, "Zoom", &a.zoom, 100, Adjustments.max_zoom, "%");
    fields.range(c, k, "Brightness", &a.brightness, -100, 100, "");
    fields.range(c, k, "Contrast", &a.contrast, -100, 100, "");
    fields.range(c, k, "Saturation", &a.saturation, -100, 100, "");
    if (!std.meta.eql(a, Adjustments.default)) {
        const row = ui.div(c).row().wFull();
        defer row.end();
        if (zeno_ui.controls.button(c, k, "Reset picture")) a = .default;
    }
    if (!std.meta.eql(a, s.playback.adjustments)) s.playback.setAdjustments(a);
}
