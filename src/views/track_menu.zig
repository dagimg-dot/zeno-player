const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

const ui = nanoui.ui;

const width = 300;
const row_height = 34;
/// A detail of this many bytes has room beside any language.
const fits = 24;
const padding = 6;
/// From the button up past the seek bar, which stays in sight when there is
/// room for a few rows above it.
const above_bar = 42;
const few = 5 * row_height;
/// What nanoui keeps clear of the window's edge.
const edge = 6;
const line_height = 2 * padding + 1;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, kind: core.Track.Kind, anchor: ui.Rect) void {
    var open = s.overlay.track_menu == kind;
    const room = anchor.y - edge - 2 * padding;
    const tight = room - above_bar < few;
    const gap: f32 = if (tight) 8 else above_bar;
    const menu = nanoui.kit.popover(c, @tagName(kind), &open, anchor, .{ .placement = .top, .width = width, .padding = padding, .gap = gap }) orelse return;
    defer menu.end();
    if (!open and s.overlay.track_menu == kind) s.overlay.track_menu = null;

    // Picking a track leaves the menu open, to try one after another.
    const rows = s.tracks.rows(c.alloc(), kind) catch return;
    {
        // As tall as its rows, until it would leave the window. What else
        // there is stays in sight under them, but not at their expense.
        const others: f32 = if (kind == .subtitle and !tight) 2 * row_height + line_height else 0;
        const list = ui.div(c).column().wFull().maxH(@max(row_height, room - gap - others)).scrollY().scrollBarFades();
        defer list.end();
        if (kind == .subtitle) {
            const off = for (rows) |r| {
                if (r.selected) break false;
            } else true;
            if (row(c, k, .{ .key = "off", .label = "Off", .selected = off })) s.tracks.select(.subtitle, null);
        }
        for (rows) |r| {
            const look: Look = .{
                .key = c.print("track-{d}", .{r.id}),
                .label = r.name,
                .short = r.is_language,
                .detail = r.detail,
                .selected = r.selected,
                .whole = if (!tellsAll(r) and s.script_fonts.covers(c, r.full)) r.full else "",
            };
            if (row(c, k, look)) s.tracks.select(kind, r.id);
        }
        if (kind == .subtitle and tight) more(c, s, k);
    }
    if (kind == .subtitle and !tight) more(c, s, k);
}

fn more(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    {
        const line = ui.div(c).row().wFull().py(padding);
        defer line.end();
        _ = c.leaf(.{ .width = .fill, .height = .{ .px = 1 }, .background = k.separator }, .none, null);
    }
    if (row(c, k, .{ .key = "add", .label = "Add subtitle file…" })) {
        s.picker.show(.add_subtitles);
        s.overlay.track_menu = null;
    }
    if (row(c, k, .{ .key = "settings", .label = "Subtitle settings" })) {
        s.settings_window.show(.subtitles);
        s.overlay.track_menu = null;
    }
}

/// Whether the row itself shows all that is known, uncut.
fn tellsAll(r: core.track_list.Row) bool {
    return std.mem.eql(u8, r.full, r.detail) and r.detail.len <= fits;
}

const Look = struct {
    key: []const u8,
    label: []const u8,
    /// The label is never cut: the detail makes room for it.
    short: bool = false,
    detail: []const u8 = "",
    selected: ?bool = null,
    whole: []const u8 = "",
};

fn row(c: *ui.Context, k: zeno_ui.Colors, look: Look) bool {
    ui.key(c, look.key);
    var r = ui.div(c).row().wFull().h(row_height).px(8).gap(8).itemsCenter().rounded(zeno_ui.round.control).hover(k.hover).control();
    if (look.whole.len > 0) r = zeno_ui.tooltip.showWhole(r, k, look.whole);
    defer r.end();
    const on = look.selected orelse false;
    {
        const mark = ui.div(c).size(16, 16).center();
        defer mark.end();
        if (on) zeno_ui.icon.draw(c, .check, 15, k.accent);
    }
    ui.text(c, look.label, .{ .size = zeno_ui.text_size.body, .weight = if (on) .semibold else .regular, .color = k.text, .truncate = if (look.short) .none else .ellipsis });
    ui.spacer(c);
    if (look.detail.len > 0) ui.text(c, look.detail, .{ .size = zeno_ui.text_size.small, .color = k.secondary, .truncate = .ellipsis });
    return zeno_ui.controls.press(c, r, .{
        .role = if (look.selected == null) .button else .radio_button,
        .label = look.label,
        .value = if (look.whole.len > 0) look.whole else look.detail,
        .selected = on,
    });
}
