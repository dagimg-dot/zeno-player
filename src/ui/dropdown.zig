const std = @import("std");
const nanoui = @import("nanoui");
const controls = @import("controls.zig");
const icon = @import("icon.zig");
const scale = @import("scale.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

const width = 176;
pub const row_height = 30;

const State = struct {
    open: bool = false,
    /// The one the keyboard or the pointer is on.
    at: usize = 0,
    frame: u64 = 0,
};

pub const Button = struct { id: u64, anchor: ?ui.Rect, focused: bool, pressed: bool };

/// What a list opens from, with the one selected.
pub fn button(c: *ui.Context, k: theme.Colors, label: []const u8, selected: []const u8, button_width: f32) Button {
    ui.key(c, "button");
    const b = ui.div(c).row().size(button_width, 30).pl(13).pr(7).gap(6).itemsCenter().rounded(scale.round.control).bg(k.stripe).border(k.separator).hover(k.hover).control();
    defer b.end();
    ui.text(c, selected, .{ .size = scale.text.body, .color = k.text, .truncate = .ellipsis });
    ui.spacer(c);
    icon.draw(c, .choose, 15, k.secondary);
    const pressed = controls.press(c, b, .{ .role = .menu_button, .label = label, .value = selected });
    const now = b.interaction();
    return .{ .id = b.id(), .anchor = now.rect, .focused = now.focused, .pressed = pressed };
}

/// A line of a list, to be ended: `at` is where the keyboard or the pointer is.
pub fn option(c: *ui.Context, k: theme.Colors, name: []const u8, at: bool, selected: bool) ui.Div {
    const row = ui.div(c).row().wFull().h(row_height).px(8).gap(8).itemsCenter().rounded(scale.round.control).control();
    if (at) _ = row.bg(k.hover);
    ui.text(c, name, .{ .size = scale.text.body, .color = k.text, .truncate = .ellipsis });
    ui.spacer(c);
    if (selected) icon.draw(c, .check, 14, k.accent);
    ui.access.describe(c, row.index, .{ .role = .radio_button, .label = name, .selected = selected });
    return row;
}

/// A button with the one selected, which opens the list of all. True when
/// another was picked.
pub fn draw(c: *ui.Context, k: theme.Colors, label: []const u8, options: []const []const u8, selected: *usize) bool {
    const state = c.state(State, label);
    // One that went out of sight while open isn't open when it is back.
    if (state.frame + 1 < c.frame) state.open = false;
    state.frame = c.frame;

    const b = button(c, k, label, options[selected.*], width);
    // Tab went on to another control, whose keys the list would take.
    if (c.focus != 0 and !b.focused) state.open = false;
    // With the keyboard on the button, Enter and Space press it: once the
    // list is open they pick from it.
    const by_key = b.pressed and state.open and c.keyboard_modality;
    if (b.pressed and !by_key) state.* = .{ .open = !state.open, .at = selected.*, .frame = c.frame };

    const list = nanoui.kit.popover(c, c.print("{s}-list", .{label}), &state.open, b.anchor, .{ .width = width, .padding = 5, .gap = 5 }) orelse return false;
    defer list.end();
    var picked: ?usize = if (by_key) state.at else null;
    if (state.open) {
        if (controls.takeKey(c, .down)) state.at = @min(state.at + 1, options.len - 1);
        if (controls.takeKey(c, .up)) state.at -|= 1;
        if (controls.takeKey(c, .enter)) picked = state.at;
    }
    for (options, 0..) |name, i| {
        ui.key(c, name);
        const row = option(c, k, name, i == state.at, i == selected.*);
        defer row.end();
        if (row.hovered() and !c.keyboard_modality) state.at = i;
        if (row.clicked()) picked = i;
    }
    const now = picked orelse return false;
    state.open = false;
    c.changed = true;
    defer selected.* = now;
    return selected.* != now;
}
