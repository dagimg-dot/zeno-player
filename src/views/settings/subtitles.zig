const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");
const command_button = @import("../command_button.zig");

const ui = nanoui.ui;
const Group = zeno_ui.fields.Group;
const Style = core.SubtitleStyle;
const name = app.Setting.label;

pub fn draw(p: Page) void {
    const now = p.s.memory.settings.subtitles;
    var style = now;
    {
        var g = p.group("Text");
        defer g.end();
        g.range(name(.size), &style.size, Style.min_size, Style.max_size, "%");
        g.choice(name(.font), Style.Font, &style.font, &.{ "Sans", "Serif", "Mono" });
        colors(&g, &style.color);
        g.choice(name(.edge), Style.Edge, &style.edge, &.{ "Outline", "Shadow", "Box" });
        g.toggle(name(.bold), "", &style.bold);
        g.toggle(name(.restyle), "Use this look for subtitles that bring their own too", &style.restyle);
    }
    {
        var g = p.group("Place and time");
        defer g.end();
        g.range(name(.position), &style.position, 0, 100, "%");
        delay(p, &g);
    }
    if (!std.meta.eql(style, now)) p.s.tracks.setStyle(style);
}

pub fn drawHeader(p: Page) void {
    if (std.meta.eql(p.s.memory.settings.subtitles, Style.default)) return;
    if (zeno_ui.controls.smallButton(p.c, p.k, "Reset look")) p.s.tracks.setStyle(.default);
}

fn colors(g: *Group, value: *Style.Color) void {
    const d = g.row(name(.color), "");
    defer d.end();
    const row = ui.div(g.c).row().gap(1);
    defer row.end();
    for (Style.palette) |p| {
        ui.key(g.c, p.name);
        const on = std.meta.eql(p.color, value.*);
        const box = ui.div(g.c).size(28, 28).center().roundedFull().control();
        defer box.end();
        {
            const dot = ui.div(g.c).size(20, 20).center().roundedFull().bg(.hex(@as(u24, p.color.r) << 16 | @as(u24, p.color.g) << 8 | p.color.b)).border(g.k.border);
            defer dot.end();
            // A ring would look like the one the keyboard draws. All of them are light.
            if (on) zeno_ui.icon.draw(g.c, .check, 14, .black);
        }
        if (zeno_ui.controls.press(g.c, box, .{ .role = .radio_button, .label = p.name, .selected = on })) value.* = p.color;
    }
}

fn delay(p: Page, g: *Group) void {
    const d = g.row(name(.delay), "");
    defer d.end();
    const row = ui.div(p.c).row().gap(2).itemsCenter();
    defer row.end();
    command_button.draw(p.c, p.s, p.k, .subtitles_sooner, .{ .icon = .remove, .size = 28, .icon_size = 15 });
    {
        const value = ui.div(p.c).row().w(56).justifyCenter();
        defer value.end();
        ui.text(p.c, p.c.print("{d:.1} s", .{p.s.player.subtitleDelay()}), .{ .size = zeno_ui.text_size.small, .color = p.k.secondary, .tabular = true });
    }
    command_button.draw(p.c, p.s, p.k, .subtitles_later, .{ .icon = .add, .size = 28, .icon_size = 15 });
}
