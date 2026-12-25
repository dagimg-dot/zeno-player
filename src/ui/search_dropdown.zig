const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const controls = @import("controls.zig");
const dropdown = @import("dropdown.zig");
const scale = @import("scale.zig");
const search_field = @import("search_field.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

const width = 260;
/// Of the button, for the long names some fonts have.
const button_width = 216;
const padding = 5;
/// Rows seen at once; the smallest settings window has room for them.
const most_rows = 8;

const State = struct {
    open: bool = false,
    /// The line the keyboard or the pointer is on, among those found.
    at: usize = 0,
    /// It is to be brought into sight.
    moved: bool = false,
    frame: u64 = 0,
};

/// A drop-down for more than a list shows at once: what is typed narrows it
/// down. The one picked, when one was, be it the one `selected`: the list
/// stays open, to try one after another.
pub fn draw(c: *ui.Context, k: theme.Colors, label: []const u8, options: []const []const u8, selected: usize, query: *ui.TextBuffer) ?usize {
    const state = c.state(State, label);
    // One that went out of sight while open isn't open when it is back.
    if (state.frame + 1 < c.frame) state.open = false;
    state.frame = c.frame;

    const button = dropdown.button(c, k, label, options[selected], button_width);
    const opened = button.pressed and !state.open;
    if (button.pressed) state.open = opened;
    if (opened) {
        query.clear();
        query.focus();
        state.at = selected;
        state.moved = true;
    }
    const was_open = state.open;
    const panel = nanoui.kit.popover(c, c.print("{s}-list", .{label}), &state.open, button.anchor, .{ .placement = .bottom_end, .width = width, .padding = padding, .gap = padding }) orelse return null;
    defer panel.end();
    // Escape closed it: the keyboard is back where it came from.
    if (was_open and !state.open and c.focus_is_text) c.focus = button.id;

    const field = search_field.draw(c, k, query, "");
    // Tab went on to another control.
    if (!opened and !field.focused and c.focus != 0) state.open = false;
    const hits = find(c.alloc(), options, query.text()) catch return null;
    if (field.changed) {
        state.at = if (query.text().len > 0) best(options, hits, query.text()) else selected;
        state.moved = true;
    }
    if (state.open and hits.len > 0) {
        state.at = @min(state.at, hits.len - 1);
        const from = state.at;
        if (controls.takeKey(c, .down)) state.at = @min(state.at + 1, hits.len - 1);
        if (controls.takeKey(c, .up)) state.at -|= 1;
        if (state.at != from) state.moved = true;
    }
    const picked = if (hits.len == 0) nothing(c, k) else rows(c, k, state, options, hits, selected);
    if (picked) |i| {
        state.at = i;
        // A click took it from the field.
        query.focus();
        c.changed = true;
        return hits[i];
    }
    if (state.open and hits.len > 0 and (field.submitted or controls.takeKey(c, .enter))) {
        c.changed = true;
        return hits[state.at];
    }
    return null;
}

/// The line that was clicked.
fn rows(c: *ui.Context, k: theme.Colors, state: *State, options: []const []const u8, hits: []const usize, selected: usize) ?usize {
    ui.key(c, "options");
    const height = dropdown.row_height * @as(f32, @floatFromInt(@min(hits.len, most_rows)));
    const to = if (state.moved) bringing(c, state.at, height) else null;
    state.moved = false;
    var list = ui.list(c, .{ .count = hits.len, .row_height = dropdown.row_height, .height = .{ .px = height }, .scroll_to = to });
    defer list.end();
    var clicked: ?usize = null;
    while (list.next()) |i| {
        const row = dropdown.option(c, k, options[hits[i]], i == state.at, hits[i] == selected);
        defer row.end();
        if (row.hovered() and !c.keyboard_modality) state.at = i;
        if (row.clicked()) clicked = i;
    }
    return clicked;
}

fn nothing(c: *ui.Context, k: theme.Colors) ?usize {
    const box = ui.div(c).row().wFull().h(dropdown.row_height).center();
    defer box.end();
    ui.text(c, "Nothing found", .{ .size = scale.text.body, .color = k.secondary });
    return null;
}

/// How far to scroll the list, whose id is next, for its line `at` to be seen.
fn bringing(c: *ui.Context, at: usize, height: f32) ?f32 {
    const from = c.scroll.get(c.peekId(null)) orelse 0;
    const top = dropdown.row_height * @as(f32, @floatFromInt(at));
    if (top < from) return top;
    if (top + dropdown.row_height > from + height) return top + dropdown.row_height - height;
    return null;
}

/// The line that fits best, which Enter picks.
fn best(options: []const []const u8, hits: []const usize, query: []const u8) usize {
    var top: usize = 0;
    var top_fit: ?core.search.Fit = null;
    for (hits, 0..) |hit, i| {
        const fit = core.search.fit(query, options[hit], "") orelse continue;
        if (top_fit != null and !fit.better(top_fit.?)) continue;
        top = i;
        top_fit = fit;
    }
    return top;
}

/// Which of the options have all words of `query`, as numbers.
fn find(arena: std.mem.Allocator, options: []const []const u8, query: []const u8) ![]const usize {
    const wanted = std.mem.trim(u8, query, " ");
    var hits: std.ArrayList(usize) = try .initCapacity(arena, options.len);
    for (options, 0..) |name, i| {
        if (wanted.len == 0 or core.search.fit(wanted, name, "") != null) hits.appendAssumeCapacity(i);
    }
    return hits.items;
}
