const std = @import("std");
const nanoui = @import("nanoui");
const icon = @import("icon.zig");
const scale = @import("scale.zig");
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

/// Whether `key` was pressed; it then goes no further. nanoui offers some keys
/// as shortcuts first, and the others only as keys.
pub fn takeKey(c: *ui.Context, comptime key: @EnumLiteral()) bool {
    const name = if (key == .delete) "forward_delete" else @tagName(key);
    if (c.shortcut(.{ .key = @field(ui.Shortcut, name) })) return true;
    if (c.input.key != key) return false;
    c.input.key = null;
    c.changed = true;
    return true;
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
    var b = ui.div(c).size(opts.size, opts.size).center().rounded(scale.round.control).control();
    b = tooltip.show(c, b, k, opts.label, opts.key);
    defer b.end();
    // Many themes have an accent that can't be told from their text.
    if (opts.active) _ = b.bg(activeFill(k));
    const ink = if (opts.disabled) k.tertiary.alpha(0.5) else if (opts.active) k.accent else k.text;
    icon.draw(c, opts.icon, opts.icon_size, ink);
    if (opts.disabled) {
        ui.access.describe(c, b.index, .{ .label = opts.label, .enabled = false });
        return false;
    }
    if (!opts.active) _ = b.hover(k.hover);
    return press(c, b, .{ .label = opts.label, .selected = opts.active });
}

fn activeFill(k: theme.Colors) ui.Color {
    return k.text.alpha(0.16);
}

pub fn button(c: *ui.Context, k: theme.Colors, label: []const u8) bool {
    return textButton(c, k, label, 34, .medium, false);
}

/// For the one most likely to be wanted of those side by side.
pub fn mainButton(c: *ui.Context, k: theme.Colors, label: []const u8) bool {
    return textButton(c, k, label, 34, .semibold, true);
}

/// For what is seldom wanted, beside a title.
pub fn smallButton(c: *ui.Context, k: theme.Colors, label: []const u8) bool {
    return textButton(c, k, label, 28, .regular, false);
}

fn textButton(c: *ui.Context, k: theme.Colors, label: []const u8, height: f32, weight: ui.Weight, filled: bool) bool {
    ui.key(c, label);
    const b = ui.div(c).row().h(height).px(height / 2 - 1).itemsCenter().rounded(scale.round.control).control();
    defer b.end();
    _ = if (filled) b.bg(k.accent).hover(k.accent.mix(k.page, 0.15)) else b.border(k.border).hover(k.hover);
    ui.text(c, label, .{ .size = scale.text.body, .weight = weight, .color = if (filled) k.accent_text else k.text });
    return press(c, b, .{ .label = label });
}

/// As wide as there is room, for what opens elsewhere.
pub fn linkButton(c: *ui.Context, k: theme.Colors, name: icon.Name, label: []const u8) bool {
    ui.key(c, label);
    const b = ui.div(c).row().wFull().h(36).gap(10).center().rounded(scale.round.control).bg(k.text.alpha(0.07)).hover(k.text.alpha(0.12)).control();
    defer b.end();
    icon.draw(c, name, 17, k.text);
    ui.text(c, label, .{ .size = scale.text.body, .weight = .medium, .color = k.text });
    return press(c, b, .{ .role = .link, .label = label });
}

pub const Way = enum { back, forward };

/// Back and forward in one, as browsers have them.
pub fn backForward(c: *ui.Context, k: theme.Colors, can: std.EnumArray(Way, bool)) ?Way {
    const pill = ui.div(c).row().size(69, 30).itemsCenter().roundedFull().clip().bg(k.text.alpha(0.055)).border(k.text.alpha(0.06));
    defer pill.end();
    var pressed: ?Way = null;
    for (std.enums.values(Way)) |way| {
        if (way == .forward) _ = c.leaf(.{ .width = .{ .px = 1 }, .height = .{ .px = 16 }, .background = k.text.alpha(0.13) }, .none, null);
        const label = if (way == .back) "Back" else "Forward";
        ui.key(c, label);
        var half = ui.div(c).grow().w(0).hFull().center();
        defer half.end();
        const on = can.get(way);
        icon.draw(c, if (way == .back) .back else .forward, 18, k.text.alpha(if (on) 1 else 0.3));
        if (on) {
            half = tooltip.show(c, half.hover(k.text.alpha(0.07)).control(), k, label, if (way == .back) "Alt Left" else "Alt Right");
            if (press(c, half, .{ .label = label })) pressed = way;
        } else ui.access.describe(c, half.index, .{ .label = label, .enabled = false });
    }
    return pressed;
}

/// A switch, only drawn: the row that holds it is what is pressed.
pub fn switchLook(c: *ui.Context, k: theme.Colors, on: bool) void {
    const track = ui.div(c).row().size(36, 20).roundedFull().p(3).itemsCenter().bg(if (on) k.accent else k.border);
    defer track.end();
    if (on) _ = track.justifyEnd();
    const knob = ui.div(c).size(14, 14).roundedFull().bg(if (on) k.accent_text else if (k.dark) k.text.mix(k.page, 0.15) else k.page).shadowSm();
    knob.end();
}

pub fn segmented(c: *ui.Context, k: theme.Colors, key: []const u8, options: []const []const u8, selected: *usize) bool {
    ui.key(c, key);
    const bar = ui.div(c).row().wFull().p(3).gap(2).rounded(scale.round.control).bg(k.stripe).border(k.separator);
    defer bar.end();
    var changed = false;
    for (options, 0..) |label, i| {
        ui.key(c, label);
        const on = selected.* == i;
        const seg = ui.div(c).row().grow().w(0).h(28).itemsCenter().justifyCenter().rounded(scale.round.control - 3).control();
        defer seg.end();
        _ = if (!on) seg.hover(k.hover) else if (k.dark) seg.bg(k.text.alpha(0.14)) else seg.bg(k.page).border(k.text.alpha(0.25)).shadowSm();
        if (press(c, seg, .{ .role = .radio_button, .label = label, .selected = on }) and !on) {
            selected.* = i;
            changed = true;
        }
        ui.text(c, label, .{ .size = scale.text.body, .weight = if (on) .semibold else .regular, .color = if (on) k.text else k.secondary });
    }
    return changed;
}

test "what is on can be told from what is off, in every theme" {
    const core = @import("zeno-core");
    var lib: core.themes.Library = .init(std.testing.allocator);
    defer lib.deinit();
    core.themes.builtin.addAll(&lib);
    lib.resolveAll();
    for (lib.themes.items) |*t| {
        const panel = t.color(.panel);
        const fill = t.color(.foreground).withAlpha(activeFill(theme.colors(t)).a).over(panel);
        const contrast = core.themes.Rgba.contrast(fill, panel);
        errdefer std.debug.print("{s}: {d:.2}\n", .{ t.name, contrast });
        try std.testing.expect(contrast >= 1.2);
    }
}
