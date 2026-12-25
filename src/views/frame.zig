const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

/// What every window's frame starts with: the theme, and a focus that shows,
/// and stays, only while the keyboard moves it or a field takes what is typed.
pub fn begin(c: *nanoui.ui.Context, s: *State, keyboard: bool) zeno_ui.Colors {
    const k = zeno_ui.theme.colors(s.look.theme());
    c.theme = zeno_ui.theme.uiTheme(k, s.installed_fonts.use(c, s.look.font()));
    c.theme_chosen = c.theme;
    c.focus_ring = if (keyboard) .{ .color = k.accent, .width = 2 } else null;
    // A frame is built again when something in it changed: a field that was
    // given the focus only then isn't known as one yet.
    const last = c.state(struct { frame: ?u64 = null }, "last-frame");
    const again = last.frame == c.frame;
    last.frame = c.frame;
    if (!keyboard and !again and (!c.focus_is_text or c.input.pressed)) c.focus = 0;
    return k;
}
