const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

/// What every window's frame starts with: the theme, and a focus that shows,
/// and stays, only while the keyboard moves it or a field takes what is typed.
pub fn begin(c: *nanoui.ui.Context, s: *const State, keyboard: bool) zeno_ui.Colors {
    const k = zeno_ui.theme.colors(s.look.theme());
    c.theme = zeno_ui.theme.uiTheme(k);
    c.theme_chosen = c.theme;
    c.focus_ring = if (keyboard) .{ .color = k.accent, .width = 2 } else null;
    if (!keyboard and (!c.focus_is_text or c.input.pressed)) c.focus = 0;
    return k;
}
