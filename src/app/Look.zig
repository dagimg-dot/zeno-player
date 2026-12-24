const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Memory = @import("Memory.zig");
const Screen = @import("zeno-screen").Screen;

const Look = @This();

screen: *Screen,
memory: *Memory,
themes: core.themes.Library,

pub fn init(gpa: std.mem.Allocator, screen: *Screen, memory: *Memory) Look {
    var look: Look = .{ .screen = screen, .memory = memory, .themes = .init(gpa) };
    core.themes.builtin.addAll(&look.themes);
    if (memory.folders) |at| system.settings.addUserThemes(memory.io, at, &look.themes);
    look.themes.resolveAll();
    return look;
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
