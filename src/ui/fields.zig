const std = @import("std");
const nanoui = @import("nanoui");
const controls = @import("controls.zig");
const slider = @import("slider.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

pub fn caption(c: *ui.Context, k: theme.Colors, label: []const u8, value: []const u8) void {
    const row = ui.div(c).row().wFull().itemsCenter();
    defer row.end();
    ui.text(c, label, .{ .size = 13, .color = k.text });
    ui.spacer(c);
    if (value.len > 0) ui.text(c, value, .{ .size = 12.5, .color = k.secondary, .tabular = true });
}

/// A whole number from `least` to `most` on a slider, in steps of five: less
/// can't be seen. `value`'s type sets what it may hold.
pub fn range(c: *ui.Context, k: theme.Colors, label: []const u8, value: anytype, least: i32, most: i32, unit: []const u8) void {
    const T = @typeInfo(@TypeOf(value)).pointer.child;
    ui.key(c, label);
    const box = ui.div(c).column().wFull().gap(6);
    defer box.end();
    const sign = if (least < 0 and value.* > 0) "+" else "";
    const text = c.print("{s}{d}{s}", .{ sign, value.*, unit });
    caption(c, k, label, text);
    const from: f32 = @floatFromInt(least);
    const length: f32 = @floatFromInt(most - least);
    const now: f32 = @floatFromInt(value.*);
    ui.key(c, "slider");
    const bar = slider.draw(c, k, .fill, 22, (now - from) / length, .{}, .{ .role = .slider, .label = label, .value = text });
    if (bar.interaction.pressed) if (bar.pointer) |at| {
        value.* = @as(T, @intFromFloat(from + @round(at * length / 5) * 5));
    };
}

/// `names` are those of the values of `T`, in order.
pub fn choice(c: *ui.Context, k: theme.Colors, label: []const u8, comptime T: type, value: *T, names: *const [std.enums.values(T).len][]const u8) void {
    ui.key(c, label);
    const box = ui.div(c).column().wFull().gap(8);
    defer box.end();
    caption(c, k, label, "");
    const values = comptime std.enums.values(T);
    var i = std.mem.indexOfScalar(T, values, value.*).?;
    if (controls.segmented(c, k, "choices", names, &i)) value.* = values[i];
}

/// True when `value` was changed.
pub fn line(c: *ui.Context, k: theme.Colors, label: []const u8, value: *ui.TextBuffer, placeholder: []const u8) bool {
    ui.key(c, label);
    const box = ui.div(c).column().wFull().gap(8);
    defer box.end();
    caption(c, k, label, "");
    ui.key(c, "text");
    return ui.textField(c, value, .{ .width = .fill, .size = 13, .placeholder = placeholder }).changed;
}

pub fn toggle(c: *ui.Context, k: theme.Colors, label: []const u8, on: *bool) void {
    ui.key(c, label);
    const row = ui.div(c).row().wFull().h(28).itemsCenter().control();
    defer row.end();
    ui.text(c, label, .{ .size = 13, .color = k.text });
    ui.spacer(c);
    controls.switchLook(c, k, on.*);
    if (controls.press(c, row, .{ .role = .switch_toggle, .label = label, .selected = on.* })) on.* = !on.*;
}
