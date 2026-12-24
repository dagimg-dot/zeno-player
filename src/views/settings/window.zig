const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const frame = @import("../frame.zig");
const keys = @import("../keys.zig");
const picture = @import("picture.zig");
const shortcuts = @import("shortcuts.zig");
const subtitles = @import("subtitles.zig");
const themes = @import("themes.zig");
const timer = @import("timer.zig");

const ui = nanoui.ui;
const State = app.State;
const Section = app.SettingsWindow.Section;

const list_width = 150;

pub fn window(s: *State, c: *ui.Context) void {
    const w = &s.settings_window;
    keys.handle(c, s, &w.keyboard, escape);
    const k = frame.begin(c, s, w.keyboard);

    const root = ui.div(c).sizeFull().row().bg(k.page);
    defer root.end();
    list(c, s, k);
    _ = c.leaf(.{ .width = .{ .px = 1 }, .height = .fill, .background = k.separator }, .none, null);

    // Each section keeps its own place when scrolled.
    ui.key(c, @tagName(w.section));
    const content = ui.div(c).column().grow().w(0).hFull().px(22).py(20).gap(20).scrollY();
    defer content.end();
    switch (w.section) {
        .subtitles => subtitles.draw(c, s, k),
        .picture => picture.draw(c, s, k),
        .timer => timer.draw(c, s, k),
        .themes => themes.draw(c, s, k),
        .shortcuts => shortcuts.draw(c, k, s),
    }
}

fn escape(s: *State) void {
    s.settings_window.close();
}

fn list(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    ui.key(c, "sections");
    const column = ui.div(c).column().w(list_width).hFull().p(10).gap(2);
    defer column.end();
    for (std.enums.values(Section)) |section| {
        ui.key(c, @tagName(section));
        const on = s.settings_window.section == section;
        const row = ui.div(c).row().wFull().h(34).px(10).itemsCenter().rounded(8).control();
        defer row.end();
        _ = if (on) row.bg(k.selected) else row.hover(k.hover);
        const label = nameOf(section);
        ui.text(c, label, .{ .size = 13, .weight = if (on) .semibold else .regular, .color = if (on) k.selected_text else k.text });
        if (zeno_ui.controls.press(c, row, .{ .role = .tab, .label = label, .selected = on })) s.settings_window.section = section;
    }
}

fn nameOf(section: Section) []const u8 {
    return switch (section) {
        .subtitles => "Subtitles",
        .picture => "Picture",
        .timer => "Timer",
        .themes => "Themes",
        .shortcuts => "Shortcuts",
    };
}
