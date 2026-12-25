//! What settings are set with: cards of rows, each a name at the left and
//! its control at the right.
const std = @import("std");
const nanoui = @import("nanoui");
const controls = @import("controls.zig");
const dropdown = @import("dropdown.zig");
const slider = @import("slider.zig");
const scale = @import("scale.zig");
const search_dropdown = @import("search_dropdown.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

const side = 16;
const radius = scale.round.card;

/// A row to point out for a moment.
pub const Spot = struct {
    /// Hashed, see `hash`.
    name: u64 = 0,
    /// From 0, not at all, to 1.
    glow: f32 = 0,
    /// Where it was drawn in the frame before.
    rect: ?ui.Rect = null,

    pub fn hash(name: []const u8) u64 {
        return std.hash.Wyhash.hash(0, name);
    }

    /// Lights up `d` if `name` is the one.
    pub fn show(spot: *Spot, d: ui.Div, k: theme.Colors, name: []const u8) void {
        if (spot.name != hash(name)) return;
        spot.rect = d.interaction().rect;
        if (spot.glow > 0) _ = d.bg(k.accent.alpha(0.2 * spot.glow));
    }
};

pub const Group = struct {
    c: *ui.Context,
    k: theme.Colors,
    spot: *Spot,
    whole: ui.Div,
    card: ui.Div,
    rows: usize = 0,
    row_height: f32 = 46,

    /// Without a `title` when what the window says above it is enough.
    pub fn begin(c: *ui.Context, k: theme.Colors, spot: *Spot, title: []const u8) Group {
        ui.key(c, if (title.len > 0) title else "group");
        const whole = ui.div(c).column().wFull().gap(9);
        if (title.len > 0) heading(c, k, title);
        return .{ .c = c, .k = k, .spot = spot, .whole = whole, .card = ui.div(c).column().wFull().rounded(radius).clip().bg(k.panel) };
    }

    pub fn end(g: Group) void {
        g.card.end();
        g.whole.end();
    }

    /// A row with only its name, and a `note` under it if there is more to
    /// say. What is drawn until its `end` is at its right.
    pub fn row(g: *Group, name: []const u8, note: []const u8) ui.Div {
        const c = g.c;
        if (g.rows > 0) {
            const line = ui.div(c).row().wFull().px(side);
            defer line.end();
            _ = c.leaf(.{ .width = .fill, .height = .{ .px = 1 }, .background = g.k.separator }, .none, null);
        }
        g.rows += 1;
        ui.key(c, name);
        var d = ui.div(c).row().wFull().px(side).gap(16).itemsCenter().rounded(radius);
        d = if (note.len > 0) d.py(11) else d.h(g.row_height);
        g.spot.show(d, g.k, name);
        const words = ui.div(c).column().grow().w(0).gap(3);
        defer words.end();
        oneLine(c, name, .{ .size = scale.text.body, .color = g.k.text, .truncate = .ellipsis });
        if (note.len > 0) oneLine(c, note, .{ .size = scale.text.small, .color = g.k.secondary, .truncate = .ellipsis });
        return d;
    }

    /// Text is cut to the row it is in, not to a column.
    fn oneLine(c: *ui.Context, text: []const u8, style: ui.TextStyle) void {
        const box = ui.div(c).row().wFull();
        defer box.end();
        ui.text(c, text, style);
    }

    pub fn toggle(g: *Group, name: []const u8, note: []const u8, on: *bool) void {
        const d = g.row(name, note).control();
        defer d.end();
        controls.switchLook(g.c, g.k, on.*);
        if (controls.press(g.c, d, .{ .role = .switch_toggle, .label = name, .selected = on.* })) on.* = !on.*;
    }

    /// A whole number from `least` to `most` on a slider, in steps of five:
    /// less can't be seen. `value`'s type sets what it may hold. One that can
    /// be below zero is filled from there.
    pub fn range(g: *Group, name: []const u8, value: anytype, least: i32, most: i32, unit: []const u8) void {
        const T = @typeInfo(@TypeOf(value)).pointer.child;
        const c = g.c;
        const d = g.row(name, "");
        defer d.end();
        const sign = if (least < 0 and value.* > 0) "+" else "";
        const text = c.print("{s}{d}{s}", .{ sign, value.*, unit });
        const from: f32 = @floatFromInt(least);
        const length: f32 = @floatFromInt(most - least);
        const now: f32 = @floatFromInt(value.*);
        const origin = @max(0, -from / length);
        ui.key(c, "slider");
        const bar = slider.draw(c, g.k, .{ .px = 184 }, 24, (now - from) / length, .{ .origin = origin, .ticks = if (origin > 0) &.{origin} else &.{}, .focusable = true }, .{ .role = .slider, .label = name, .value = text });
        const number = ui.div(c).row().w(41).justifyEnd();
        ui.text(c, text, .{ .size = scale.text.small, .color = g.k.secondary, .tabular = true });
        number.end();
        if (bar.interaction.pressed) if (bar.pointer) |at| {
            value.* = @as(T, @intFromFloat(from + @round(at * length / 5) * 5));
        };
        const steps = if (bar.interaction.focused) arrows(c) else bar.interaction.a11y_step;
        if (steps != 0) value.* = @intCast(std.math.clamp(@as(i32, value.*) + 5 * @as(i32, steps), least, most));
    }

    /// Which way they move what the keyboard is on.
    fn arrows(c: *ui.Context) i8 {
        if (controls.takeKey(c, .right) or controls.takeKey(c, .up)) return 1;
        if (controls.takeKey(c, .left) or controls.takeKey(c, .down)) return -1;
        return 0;
    }

    /// All of a few short choices side by side. `names` are those of the
    /// values of `T`, in order.
    pub fn choice(g: *Group, name: []const u8, comptime T: type, value: *T, names: *const [std.enums.values(T).len][]const u8) void {
        const d = g.row(name, "");
        defer d.end();
        const values = comptime std.enums.values(T);
        var i = std.mem.indexOfScalar(T, values, value.*).?;
        const box = ui.div(g.c).row().w(64 * @as(f32, values.len) + 6);
        defer box.end();
        if (controls.segmented(g.c, g.k, "choices", names, &i)) value.* = values[i];
    }

    /// One of more or longer choices, in a list that opens.
    pub fn pick(g: *Group, name: []const u8, comptime T: type, value: *T, names: *const [std.enums.values(T).len][]const u8) void {
        const d = g.row(name, "");
        defer d.end();
        const values = comptime std.enums.values(T);
        var i = std.mem.indexOfScalar(T, values, value.*).?;
        if (dropdown.draw(g.c, g.k, name, names, &i)) value.* = values[i];
    }

    /// One of many, in a list that is searched. The one picked, when one was.
    pub fn search(g: *Group, name: []const u8, options: []const []const u8, selected: usize, query: *ui.TextBuffer) ?usize {
        const d = g.row(name, "");
        defer d.end();
        return search_dropdown.draw(g.c, g.k, name, options, selected, query);
    }

    /// True when `value` was changed.
    pub fn entry(g: *Group, name: []const u8, value: *ui.TextBuffer, placeholder: []const u8) bool {
        const d = g.row(name, "");
        defer d.end();
        // Each has its own caret, and its own way back with Ctrl Z.
        ui.key(g.c, g.c.print("text-{x}", .{@intFromPtr(value)}));
        return ui.textField(g.c, value, .{ .width = .{ .px = 240 }, .size = scale.text.body, .placeholder = placeholder }).changed;
    }
};

pub fn heading(c: *ui.Context, k: theme.Colors, title: []const u8) void {
    ui.text(c, title, .{ .size = scale.text.body, .weight = .semibold, .color = k.secondary });
}
