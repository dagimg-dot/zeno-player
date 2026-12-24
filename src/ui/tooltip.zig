const nanoui = @import("nanoui");
const scale = @import("scale.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

const Tip = struct { label: []const u8, key: []const u8, k: theme.Colors };

pub fn show(c: *ui.Context, d: ui.Div, k: theme.Colors, label: []const u8, key: []const u8) ui.Div {
    const tip = c.alloc().create(Tip) catch return d;
    tip.* = .{ .label = label, .key = key, .k = k };
    return d.tooltipWith(@as(*const Tip, tip), draw, .{
        .delay = 0.5,
        .background = k.panel.mix(k.text, 0.04),
        .border = k.border,
        .padding = .xy(10, 7),
        .radius = scale.round.control,
        .max_width = 360,
        .themed = false,
    });
}

pub fn showWhole(d: ui.Div, k: theme.Colors, text: []const u8) ui.Div {
    return d.tooltip(text, .{
        .delay = 0.4,
        .background = k.panel.mix(k.text, 0.04),
        .border = k.border,
        .padding = .xy(10, 7),
        .radius = scale.round.control,
        .max_width = 340,
        .themed = false,
        .text = .{ .size = scale.text.body, .color = k.text, .wrap = true },
    });
}

fn draw(tip: *const Tip, c: *ui.Context) void {
    const row = ui.div(c).row().gap(12).itemsCenter();
    defer row.end();
    ui.text(c, tip.label, .{ .size = scale.text.body, .weight = .medium, .color = tip.k.text });
    if (tip.key.len > 0) keycap(c, tip.k, tip.key);
}

pub fn keycap(c: *ui.Context, k: theme.Colors, label: []const u8) void {
    const cap = ui.div(c).row().h(20).minW(20).px(6).itemsCenter().justifyCenter().rounded(scale.round.small)
        .bg(k.stripe).border(k.border).shadow(.{ .color = k.border, .blur = 0, .y = 1 });
    defer cap.end();
    ui.text(c, label, .{ .size = scale.text.small, .weight = .semibold, .color = k.text });
}
