const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const panel = @import("panel.zig");

const ui = nanoui.ui;
const controls = zeno_ui.controls;
const theme = zeno_ui.theme;
const Theme = core.themes.Theme;
const Appearance = core.settings.Appearance;
const per_row = 2;

pub fn draw(c: *ui.Context, s: *State, k: theme.Colors) void {
    panel.header(c, s, k, "Themes");
    {
        const row = ui.div(c).row().wFull().px(14).pb(12);
        defer row.end();
        const modes = [_]Appearance{ .dark, .light, .system };
        var i: usize = std.mem.indexOfScalar(Appearance, &modes, s.memory.settings.appearance).?;
        if (controls.segmented(c, k, "appearance", &.{ "Dark", "Light", "System" }, &i)) s.look.setAppearance(modes[i]);
    }
    const dark = s.look.isDark();
    const shown = sorted(c, s.look.themes.themes.items, dark);
    const chosen = s.look.themeFor(dark);
    ui.key(c, if (dark) "dark-themes" else "light-themes");
    const scroll = ui.div(c).column().wFull().grow().h(0).px(14).pb(14).gap(10).scrollY();
    defer scroll.end();
    var start: usize = 0;
    while (start < shown.len) : (start += per_row) {
        ui.key(c, c.print("row-{d}", .{start}));
        const row = ui.div(c).row().wFull().gap(10);
        defer row.end();
        for (start..start + per_row) |i| {
            if (i < shown.len) {
                card(c, s, k, shown[i], shown[i] == chosen);
            } else {
                // Keeps the last row's card as wide as the others.
                const gap = ui.div(c).grow().w(0);
                gap.end();
            }
        }
    }
}

/// Graphite first, then by name, so a family's themes sit together.
fn sorted(c: *ui.Context, all: []const Theme, dark: bool) []const *const Theme {
    var list = std.ArrayList(*const Theme).initCapacity(c.alloc(), all.len) catch return &.{};
    for (all) |*t| if (t.dark == dark) list.appendAssumeCapacity(t);
    std.mem.sort(*const Theme, list.items, {}, struct {
        fn less(_: void, a: *const Theme, b: *const Theme) bool {
            const a_first = std.mem.startsWith(u8, a.id, "graphite-");
            const b_first = std.mem.startsWith(u8, b.id, "graphite-");
            if (a_first != b_first) return a_first;
            return std.ascii.lessThanIgnoreCase(a.name, b.name);
        }
    }.less);
    return list.items;
}

fn card(c: *ui.Context, s: *State, k: theme.Colors, t: *const Theme, chosen: bool) void {
    ui.key(c, t.id);
    const box = ui.div(c).column().grow().w(0).p(5).gap(6).rounded(12).control();
    defer box.end();
    _ = if (chosen) box.border(k.accent).borderW(2) else box.border(k.separator).hover(k.hover);
    preview(c, t);
    const label = ui.div(c).row().wFull().px(4).pb(2);
    defer label.end();
    ui.text(c, t.name, .{ .size = 12.5, .weight = if (chosen) .semibold else .regular, .color = k.text, .truncate = .ellipsis });
    if (controls.press(c, box, .{ .role = .radio_button, .label = t.name, .selected = chosen }) and !chosen) s.look.choose(t);
}

fn preview(c: *ui.Context, t: *const Theme) void {
    const col = theme.color;
    const box = ui.div(c).row().wFull().h(74).rounded(8).clip().bg(col(t.color(.background))).border(col(t.color(.hairline)));
    defer box.end();
    {
        const stage = ui.div(c).column().grow().w(0).hFull().justifyEnd().p(5);
        defer stage.end();
        const bar = ui.div(c).column().wFull().h(22).rounded(5).px(5).justifyCenter().gap(4).bg(col(t.color(.panel))).border(col(t.color(.hairline)));
        defer bar.end();
        const seek = ui.div(c).row().wFull().h(3).roundedFull().bg(col(t.color(.border)));
        line(c, 26, 3, col(t.color(.accent)));
        seek.end();
        line(c, 14, 3, col(t.color(.muted)));
    }
    const list = ui.div(c).column().w(46).hFull().p(5).gap(5).bg(col(t.color(.stripe)));
    defer list.end();
    line(c, 22, 4, col(t.color(.foreground)));
    {
        const playing = ui.div(c).row().wFull().h(10).rounded(3).px(3).itemsCenter().bg(col(t.color(.selection_bg)));
        defer playing.end();
        line(c, 20, 3, col(t.color(.selection_fg)));
    }
    line(c, 30, 3, col(t.color(.muted)));
    line(c, 24, 3, col(t.color(.muted)));
}

fn line(c: *ui.Context, width: f32, height: f32, color: ui.Color) void {
    _ = c.leaf(.{ .width = .{ .px = width }, .height = .{ .px = height }, .background = color, .radius = height / 2 }, .none, null);
}
