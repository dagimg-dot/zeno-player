const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Memory = @import("Memory.zig");
const Screen = @import("zeno-screen").Screen;
const zeno_ui = @import("zeno-ui");

const Look = @This();

screen: *Screen,
memory: *Memory,
themes: core.themes.Library,

pub fn init(gpa: std.mem.Allocator, screen: *Screen, memory: *Memory) Look {
    var look: Look = .{ .screen = screen, .memory = memory, .themes = .init(gpa) };
    core.themes.builtin.addAll(&look.themes);
    if (memory.folders) |at| system.settings.addUserThemes(memory.io, at, &look.themes);
    look.themes.resolveAll();
    look.tellProblems();
    return look;
}

/// Of the person's own themes: all of Zeno's are sound.
fn tellProblems(look: *const Look) void {
    for (look.themes.themes.items) |*t| {
        if (t.unreadable > 0) std.log.warn("theme {s}: {d} of its colours can't be read", .{ t.id, t.unreadable });
    }
    const problems = look.themes.problems.items;
    for (problems) |p| std.log.warn("theme {s}, line {d}: should be {s}", .{ p.id, p.line, p.message });
    if (problems.len == 0) return;
    var title: [128]u8 = undefined;
    var detail: [256]u8 = undefined;
    const first = problems[0];
    look.memory.notices.warn(
        if (problems.len == 1)
            std.fmt.bufPrint(&title, "Couldn't read the theme {s}", .{first.id}) catch "Couldn't read a theme"
        else
            std.fmt.bufPrint(&title, "Couldn't read {d} themes", .{problems.len}) catch "Couldn't read some themes",
        std.fmt.bufPrint(&detail, "Line {d} of {s}.toml should be {s}.", .{ first.line, first.id, first.message }) catch "",
    );
}

pub fn deinit(look: *Look) void {
    look.themes.deinit();
}

pub fn isDark(look: *const Look) bool {
    return switch (look.memory.settings.appearance) {
        .system => nanoui.isDark(),
        .light => false,
        .dark => true,
    };
}

pub fn theme(look: *const Look) *const core.themes.Theme {
    return look.themeFor(look.isDark());
}

/// What a window starts in. An installed font is only taken up by its view.
pub fn firstTheme(look: *const Look) nanoui.ui.Theme {
    return zeno_ui.theme.uiTheme(zeno_ui.theme.colors(look.theme()), zeno_ui.fonts.own(look.font()) orelse zeno_ui.fonts.names[0]);
}

/// The font chosen, installed or not.
pub fn font(look: *const Look) []const u8 {
    return look.memory.settings.font.slice();
}

/// The one chosen for dark or light, or Graphite when that one is gone.
pub fn themeFor(look: *const Look, dark: bool) *const core.themes.Theme {
    const settings = &look.memory.settings;
    const chosen = if (dark) settings.dark_theme.slice() else settings.light_theme.slice();
    const graphite = if (dark) "graphite-dark" else "graphite-light";
    return look.themes.find(chosen) orelse look.themes.find(graphite).?;
}

pub fn choose(look: *Look, theme_chosen: *const core.themes.Theme) void {
    const settings = &look.memory.settings;
    if (theme_chosen.dark) settings.dark_theme.set(theme_chosen.id) else settings.light_theme.set(theme_chosen.id);
    look.memory.saveSettings();
    look.screen.redrawAll();
}

pub fn setAppearance(look: *Look, appearance: core.settings.Appearance) void {
    look.memory.settings.appearance = appearance;
    look.memory.saveSettings();
    look.screen.redrawAll();
}

pub fn setFont(look: *Look, name: []const u8) void {
    look.memory.settings.font.set(name);
    look.memory.saveSettings();
    look.screen.redrawAll();
}
