const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const command_button = @import("command_button.zig");
const panel = @import("panel.zig");

const ui = nanoui.ui;
const controls = zeno_ui.controls;
const fields = zeno_ui.fields;
const Style = core.SubtitleStyle;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    panel.header(c, s, k, "Subtitles");
    const rows = panel.beginFields(c);
    defer rows.end();

    const now = s.memory.settings.subtitles;
    var style = now;
    fields.range(c, k, "Size", &style.size, Style.min_size, Style.max_size, "%");
    fields.range(c, k, "Position", &style.position, 0, 100, "%");
    fields.choice(c, k, "Font", Style.Font, &style.font, &.{ "Sans", "Serif", "Mono" });
    fields.choice(c, k, "Edge", Style.Edge, &style.edge, &.{ "Outline", "Shadow", "Box" });
    colors(c, k, &style.color);
    fields.toggle(c, k, "Bold", &style.bold);
    fields.toggle(c, k, "Restyle ASS subtitles", &style.restyle);
    timing(c, s, k);
    if (!std.meta.eql(style, Style.default)) {
        const row = ui.div(c).row().wFull();
        defer row.end();
        if (controls.button(c, k, "Reset look")) style = .default;
    }
    if (!std.meta.eql(style, now)) s.tracks.setStyle(style);
}

fn colors(c: *ui.Context, k: zeno_ui.Colors, value: *Style.Color) void {
    ui.key(c, "colour");
    const box = ui.div(c).column().wFull().gap(8);
    defer box.end();
    fields.caption(c, k, "Colour", "");
    const row = ui.div(c).row().wFull().justifyBetween();
    defer row.end();

    for (Style.palette) |p| {
        ui.key(c, p.name);
        const on = std.meta.eql(p.color, value.*);
        const ring = ui.div(c).size(34, 34).center().roundedFull().border(if (on) k.accent else k.page).borderW(2).control();
        defer ring.end();
        const dot = ui.div(c).size(24, 24).roundedFull().bg(.hex(@as(u24, p.color.r) << 16 | @as(u24, p.color.g) << 8 | p.color.b)).border(k.border);
        dot.end();
        if (controls.press(c, ring, .{ .role = .radio_button, .label = p.name, .selected = on })) value.* = p.color;
    }
}

fn timing(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    ui.key(c, "timing");
    const row = ui.div(c).row().wFull().gap(2).itemsCenter();
    defer row.end();
    ui.text(c, "Delay", .{ .size = 13, .color = k.text });
    ui.spacer(c);

    command_button.draw(c, s, k, .subtitles_sooner, .{ .icon = .remove, .size = 32, .icon_size = 17 });
    {
        const value = ui.div(c).row().w(58).justifyCenter();
        defer value.end();
        ui.text(c, c.print("{d:.1} s", .{s.player.subtitleDelay()}), .{ .size = 12.5, .color = k.secondary, .tabular = true });
    }
    command_button.draw(c, s, k, .subtitles_later, .{ .icon = .add, .size = 32, .icon_size = 17 });
}
