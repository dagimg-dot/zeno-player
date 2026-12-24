const std = @import("std");
const nanoui = @import("nanoui");
const core = @import("zeno-core");
const fonts = @import("fonts.zig");

const ui = nanoui.ui;
const Color = ui.Color;
const Theme = core.themes.Theme;

pub const Colors = struct {
    dark: bool,
    page: Color,
    panel: Color,
    text: Color,
    secondary: Color,
    tertiary: Color,
    separator: Color,
    border: Color,
    hover: Color,
    selected: Color,
    selected_text: Color,
    stripe: Color,
    accent: Color,
    accent_text: Color,
    danger: Color,
    success: Color,
};

pub fn color(c: core.themes.Rgba) Color {
    return .{
        .r = @as(f32, @floatFromInt(c.r)) / 255,
        .g = @as(f32, @floatFromInt(c.g)) / 255,
        .b = @as(f32, @floatFromInt(c.b)) / 255,
        .a = @as(f32, @floatFromInt(c.a)) / 255,
    };
}

pub fn colors(t: *const Theme) Colors {
    return .{
        .dark = t.dark,
        .page = color(t.color(.background)),
        .panel = color(t.color(.panel)),
        .text = color(t.color(.foreground)),
        .secondary = color(t.color(.muted)),
        .tertiary = color(t.color(.placeholder)),
        .separator = color(t.color(.hairline)),
        .border = color(t.color(.border)),
        .hover = color(t.color(.hover)),
        .selected = color(t.color(.selection_bg)),
        .selected_text = color(t.color(.selection_fg)),
        .stripe = color(t.color(.stripe)),
        .accent = color(t.color(.accent)),
        .accent_text = color(t.color(.accent_fg)),
        .danger = color(t.color(.danger)),
        .success = color(t.color(.success)),
    };
}

/// What nanoui's own menus and toasts read. The window itself stays clear, so
/// the video under it shows wherever a view draws nothing.
pub fn uiTheme(k: Colors) ui.Theme {
    var t: ui.Theme = if (k.dark) .dark_theme else .light;
    t.dark = k.dark;
    t.background = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    t.surface = k.panel;
    t.surface_hover = k.hover;
    t.text = k.text;
    t.muted = k.secondary;
    t.border = k.separator;
    t.accent = k.accent;
    t.accent_hover = k.accent.mix(k.page, 0.15);
    t.accent_text = k.accent_text;
    t.track = k.border;
    t.knob = k.page;
    t.danger = k.danger;
    t.success = k.success;
    t.shadow = Color.black.alpha(if (k.dark) 0.45 else 0.14);
    t.font = fonts.family;
    t.mono_font = fonts.family;
    return t;
}

test "every theme's panels are opaque, and the window under them clear" {
    var lib: core.themes.Library = .init(std.testing.allocator);
    defer lib.deinit();
    core.themes.builtin.addAll(&lib);
    lib.resolveAll();
    for (lib.themes.items) |*t| {
        const k = colors(t);
        try std.testing.expectEqual(1, k.page.a);
        try std.testing.expectEqual(0, uiTheme(k).background.a);
        try std.testing.expectEqualStrings(fonts.family, uiTheme(k).font.?);
    }
}
