const core = @import("zeno-core");
const nanoui = @import("nanoui");
const Notices = @import("Notices.zig");
const Screen = @import("zeno-screen").Screen;

/// What is set once, not while watching, in a window of its own. Without a
/// `view` to draw it, as in tests, only what it would show is kept.
const SettingsWindow = @This();

pub const Section = enum { subtitles, picture, timer, themes, shortcuts };

screen: *Screen,
notices: *Notices,
view: ?nanoui.ui.View = null,
open: bool = false,
section: Section = .subtitles,
/// The keyboard moves the focus there.
keyboard: bool = false,

/// Closes it when that section is what it shows.
pub fn toggle(w: *SettingsWindow, section: Section) void {
    if (w.open and w.section == section) w.close() else w.show(section);
}

pub fn show(w: *SettingsWindow, section: Section) void {
    w.section = section;
    if (w.open) return w.screen.redrawAll();
    w.open = true;
    w.screen.openDialog(.{
        .title = "Zeno settings",
        .width = 700,
        .height = 580,
        .min_width = 460,
        .min_height = 320,
        .view = w.view orelse return,
        .closed = .of(w, closed),
    }) catch |e| {
        w.open = false;
        w.notices.warn("Couldn't open the settings", @errorName(e));
    };
}

pub fn close(w: *SettingsWindow) void {
    w.open = false;
    w.screen.closeDialog();
}

fn closed(w: *SettingsWindow) void {
    w.open = false;
    w.keyboard = false;
    w.screen.redraw();
}
