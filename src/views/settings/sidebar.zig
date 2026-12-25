const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const sight = @import("../sight.zig");

const ui = nanoui.ui;
const Colors = zeno_ui.Colors;
const Hit = app.settings_search.Hit;
const Section = app.Section;
const State = app.State;

pub const width = 214;

/// Those about what is played, and those about Zeno itself.
const groups = [_][]const Section{ &.{ .subtitles, .picture, .timer }, &.{ .appearance, .shortcuts, .about } };

/// Which line of what was found Enter opens.
const Picked = struct { line: usize = 0, moved: bool = false };

pub fn draw(c: *ui.Context, s: *State, k: Colors) void {
    ui.key(c, "sidebar");
    const side = ui.div(c).column().w(width).hFull().px(10).pt(12).gap(10);
    defer side.end();

    const query = &s.settings_window.query;
    if (c.shortcut(.{ .key = 'f', .cmd = true })) query.focus();
    const field = zeno_ui.search_field.draw(c, k, query, "Ctrl F");
    if (field.focused and query.text().len > 0 and c.shortcut(.{ .key = ui.Shortcut.escape })) query.clear();
    const step: i2 = if (!field.focused) 0 else if (c.shortcut(.{ .key = ui.Shortcut.down })) 1 else if (c.shortcut(.{ .key = ui.Shortcut.up })) -1 else 0;

    const wanted = std.mem.trim(u8, query.text(), " ");
    ui.key(c, if (wanted.len > 0) "found" else "sections");
    const list = ui.div(c).column().wFull().h(0).grow().pb(10).gap(2).scrollY().scrollEdgeFade(10).scrollBarFades();
    defer list.end();
    if (wanted.len == 0) {
        if (step != 0) s.settings_window.go(neighbour(s.settings_window.section(), step));
        if (field.submitted) c.focus = 0;
        return sections(c, s, k);
    }

    const hits = app.settings_search.find(c.alloc(), s, wanted) catch return;
    if (hits.len == 0) {
        const nothing = ui.div(c).row().wFull().h(44).center();
        defer nothing.end();
        return ui.text(c, "Nothing found", .{ .size = zeno_ui.text_size.body, .color = k.secondary });
    }
    const picked = c.state(Picked, "picked");
    if (field.changed) {
        picked.* = .{ .line = app.settings_search.best(hits) };
        c.scroll.put(c.gpa, list.id(), 0) catch {}; // It only stays scrolled.
    }
    picked.line = moved(@min(picked.line, hits.len - 1), step, hits.len);
    if (step != 0) picked.moved = true;
    var chosen: ?Hit = if (field.submitted) hits[picked.line] else null;
    for (hits, 0..) |hit, i| {
        const row = begin(c, k, hit.section, hit.name, i == picked.line);
        defer row.end();
        if (i == picked.line and picked.moved) {
            if (row.interaction().rect) |rect| sight.bring(c, list.id(), rect, 4);
            picked.moved = false;
        }
        if (zeno_ui.controls.press(c, row, .{ .label = hit.name orelse hit.section.label(), .selected = i == picked.line })) chosen = hit;
    }
    if (chosen) |hit| {
        s.settings_window.goTo(hit.section, hit.name);
        // The player's keys work again.
        c.focus = 0;
    }
}

fn sections(c: *ui.Context, s: *State, k: Colors) void {
    for (groups, 0..) |group, i| {
        if (i > 0) {
            const line = ui.div(c).row().wFull().px(6).py(7);
            defer line.end();
            _ = c.leaf(.{ .width = .fill, .height = .{ .px = 1 }, .background = k.separator }, .none, null);
        }
        for (group) |section| {
            const on = s.settings_window.section() == section;
            const row = begin(c, k, section, null, on);
            defer row.end();
            if (zeno_ui.controls.press(c, row, .{ .role = .tab, .label = section.label(), .selected = on })) s.settings_window.go(section);
        }
    }
}

/// A line for a page, or for what `name` calls on it.
fn begin(c: *ui.Context, k: Colors, section: Section, name: ?[]const u8, on: bool) ui.Div {
    const label = name orelse section.label();
    ui.key(c, c.print("{t}-{s}", .{ section, label }));
    const row = ui.div(c).row().wFull().h(if (name == null) 34 else 30).pl(if (name == null) 9 else 37).pr(9).gap(11).itemsCenter().rounded(zeno_ui.round.control).control();
    _ = if (on) row.bg(k.text.alpha(0.1)) else row.hover(k.text.alpha(0.05));
    if (name == null) zeno_ui.icon.draw(c, iconOf(section), 17, if (on) k.text else k.secondary);
    ui.text(c, label, .{ .size = zeno_ui.text_size.body, .color = if (on or name == null) k.text else k.secondary, .truncate = .ellipsis });
    return row;
}

fn iconOf(section: Section) zeno_ui.icon.Name {
    return switch (section) {
        .subtitles => .subtitles,
        .picture => .picture,
        .timer => .timer,
        .appearance => .appearance,
        .shortcuts => .shortcuts,
        .about => .zeno,
    };
}

fn neighbour(section: Section, step: i2) Section {
    const all = comptime groups[0] ++ groups[1];
    return all[moved(std.mem.indexOfScalar(Section, all, section).?, step, all.len)];
}

fn moved(from: usize, step: i2, count: usize) usize {
    return switch (step) {
        1 => @min(from + 1, count - 1),
        -1 => from -| 1,
        else => from,
    };
}

test "every section is in the sidebar, once" {
    for (std.enums.values(Section)) |section| {
        var n: usize = 0;
        for (groups) |group| n += std.mem.count(Section, group, &.{section});
        try std.testing.expectEqual(1, n);
    }
}
