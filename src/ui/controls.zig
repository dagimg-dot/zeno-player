const nanoui = @import("nanoui");
const icon = @import("icon.zig");
const theme = @import("theme.zig");
const tooltip = @import("tooltip.zig");

const ui = nanoui.ui;

/// Makes `d` a control that Tab stops on and a screen reader reads as `desc`.
/// True when it was pressed this frame, as are all the controls here.
pub fn press(c: *ui.Context, d: ui.Div, desc: ui.access.Describe) bool {
    const it = c.interact(d.index, .{ .focusable = true });
    ui.access.describe(c, d.index, desc);
    if (it.clicked) c.changed = true;
    return it.clicked;
}

pub const IconButton = struct {
    icon: icon.Name,
    label: []const u8,
    key: []const u8 = "",
    /// What it opens is open, or what it turns on is on.
    active: bool = false,
    disabled: bool = false,
    size: f32 = 34,
    icon_size: f32 = 19,
};

pub fn iconButton(c: *ui.Context, k: theme.Colors, opts: IconButton) bool {
    ui.key(c, opts.label);
    var b = ui.div(c).size(opts.size, opts.size).center().rounded(opts.size * 0.28).control();
    b = tooltip.show(c, b, k, opts.label, opts.key);
    defer b.end();
    const ink = if (opts.disabled) k.tertiary.alpha(0.5) else if (opts.active) k.accent else k.text;
    icon.draw(c, opts.icon, opts.icon_size, ink);
    if (opts.disabled) {
        ui.access.describe(c, b.index, .{ .label = opts.label, .enabled = false });
        return false;
    }
    _ = b.hover(k.hover);
    return press(c, b, .{ .label = opts.label, .selected = opts.active });
}

pub fn button(c: *ui.Context, k: theme.Colors, label: []const u8) bool {
    ui.key(c, label);
    const b = ui.div(c).row().h(34).px(16).itemsCenter().rounded(9).border(k.border).hover(k.hover).control();
    defer b.end();
    ui.text(c, label, .{ .size = 13, .weight = .medium, .color = k.text });
    return press(c, b, .{ .label = label });
}

/// A switch, only drawn: the row that holds it is what is pressed.
pub fn switchLook(c: *ui.Context, k: theme.Colors, on: bool) void {
    const track = ui.div(c).row().size(40, 24).rounded(12).p(3).itemsCenter().bg(if (on) k.accent else k.border);
    defer track.end();
    if (on) _ = track.justifyEnd();
    const knob = ui.div(c).size(18, 18).roundedFull().bg(if (on) k.accent_text else k.page).shadowSm();
    knob.end();
}

pub fn segmented(c: *ui.Context, k: theme.Colors, key: []const u8, options: []const []const u8, selected: *usize) bool {
    ui.key(c, key);
    const bar = ui.div(c).row().wFull().p(3).gap(2).rounded(9).bg(k.stripe).border(k.separator);
    defer bar.end();
    var changed = false;
    for (options, 0..) |label, i| {
        ui.key(c, label);
        const on = selected.* == i;
        const seg = ui.div(c).row().grow().w(0).h(28).itemsCenter().justifyCenter().rounded(7).control();
        defer seg.end();
        if (on) _ = seg.bg(k.page).shadowSm() else _ = seg.hover(k.hover);
        if (press(c, seg, .{ .role = .radio_button, .label = label, .selected = on }) and !on) {
            selected.* = i;
            changed = true;
        }
        ui.text(c, label, .{ .size = 12.5, .weight = if (on) .semibold else .regular, .color = if (on) k.text else k.secondary });
    }
    return changed;
}
