const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");

const ui = nanoui.ui;
const theme = zeno_ui.theme;
const Theme = core.themes.Theme;
const Appearance = core.settings.Appearance;
/// Of a theme's card, for the longest name in bold; they share what room
/// there is.
const least_width = 162;
const gap = 10;

pub fn draw(p: Page) void {
    const c = p.c;
    const look = &p.s.look;
    {
        var g = p.group("");
        defer g.end();
        var appearance = p.s.memory.settings.appearance;
        g.choice(app.Setting.label(.mode), Appearance, &appearance, &.{ "System", "Light", "Dark" });
        if (appearance != p.s.memory.settings.appearance) look.setAppearance(appearance);
        const fonts = p.s.installed_fonts.names(c.alloc()) catch &zeno_ui.fonts.names;
        if (g.search(app.Setting.label(.interface_font), fonts, indexOf(fonts, look.font()), &p.s.settings_window.font_query)) |i| look.setFont(fonts[i]);
    }
    const dark = look.isDark();
    const shown = sorted(c, look.themes.themes.items, dark);
    const chosen = look.themeFor(dark);
    const title = if (dark) "Dark themes" else "Light themes";
    ui.key(c, title);
    const cards = ui.div(c).column().wFull().gap(gap);
    defer cards.end();
    zeno_ui.fields.heading(c, p.k, title);
    const per_row: usize = @intFromFloat(@max(1, @floor((p.width + gap) / (least_width + gap))));
    var start: usize = 0;
    while (start < shown.len) : (start += per_row) {
        ui.key(c, c.print("row-{d}", .{start}));
        const row = ui.div(c).row().wFull().gap(gap);
        defer row.end();
        for (start..start + per_row) |i| {
            if (i < shown.len) {
                card(p, shown[i], shown[i] == chosen);
            } else {
                // Keeps the last row's card as wide as the others.
                const empty = ui.div(c).grow().w(0);
                empty.end();
            }
        }
    }
}

/// The first, which Zeno has itself, when `name` isn't there.
fn indexOf(fonts: []const []const u8, name: []const u8) usize {
    for (fonts, 0..) |font, i| if (std.ascii.eqlIgnoreCase(font, name)) return i;
    return 0;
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

fn card(p: Page, t: *const Theme, chosen: bool) void {
    const c = p.c;
    const k = p.k;
    ui.key(c, t.id);
    const box = ui.div(c).column().grow().w(0).p(5).gap(6).rounded(zeno_ui.round.card).control();
    defer box.end();
    p.spot.show(box, k, t.name);
    _ = if (chosen) box.border(k.accent).borderW(2) else box.border(k.separator).hover(k.hover);
    preview(c, t);
    const label = ui.div(c).row().wFull().px(4).pb(2);
    defer label.end();
    ui.text(c, t.name, .{ .size = zeno_ui.text_size.small, .weight = if (chosen) .semibold else .regular, .color = k.text, .truncate = .ellipsis });
    if (zeno_ui.controls.press(c, box, .{ .role = .radio_button, .label = t.name, .selected = chosen }) and !chosen) p.s.look.choose(t);
}

fn preview(c: *ui.Context, t: *const Theme) void {
    const col = theme.color;
    const box = ui.div(c).row().wFull().h(74).rounded(zeno_ui.round.control).clip().bg(col(t.color(.background))).border(col(t.color(.hairline)));
    defer box.end();
    {
        const stage = ui.div(c).column().grow().w(0).hFull().justifyEnd().p(5);
        defer stage.end();
        const bar = ui.div(c).column().wFull().h(22).rounded(zeno_ui.round.small).px(5).justifyCenter().gap(4).bg(col(t.color(.panel))).border(col(t.color(.hairline)));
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
        const playing = ui.div(c).row().wFull().h(10).rounded(zeno_ui.round.small).px(3).itemsCenter().bg(col(t.color(.selection_bg)));
        defer playing.end();
        line(c, 20, 3, col(t.color(.selection_fg)));
    }
    line(c, 30, 3, col(t.color(.muted)));
    line(c, 24, 3, col(t.color(.muted)));
}

fn line(c: *ui.Context, width: f32, height: f32, color: ui.Color) void {
    _ = c.leaf(.{ .width = .{ .px = width }, .height = .{ .px = height }, .background = color, .radius = height / 2 }, .none, null);
}
