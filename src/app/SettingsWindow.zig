const core = @import("zeno-core");
const nanoui = @import("nanoui");
const Look = @import("Look.zig");
const Notices = @import("Notices.zig");
const Player = @import("zeno-player").Player;
const Screen = @import("zeno-screen").Screen;
const Section = @import("setting.zig").Section;

/// What is set once, not while watching, in a window of its own. Without a
/// `view` to draw it, as in tests, only what it would show is kept.
const SettingsWindow = @This();

const History = core.History(Section, 32);

pub const width = 880;
pub const height = 620;
pub const min_width = 640;
pub const min_height = 400;

screen: *Screen,
look: *const Look,
notices: *Notices,
player: *Player,
view: ?nanoui.ui.View = null,
open: bool = false,
visited: History = .init(.subtitles),
/// What is looked for, as it is typed.
query: nanoui.ui.TextBuffer = .{},
/// The same, in the list of fonts.
font_query: nanoui.ui.TextBuffer = .{},
/// By name, what the page is to bring into sight.
found: ?[]const u8 = null,
/// The keyboard moves the focus there.
keyboard: bool = false,

pub fn deinit(w: *SettingsWindow) void {
    w.query.deinit();
    w.font_query.deinit();
}

pub fn section(w: *const SettingsWindow) Section {
    return w.visited.current();
}

/// Closes it when that section is what it shows.
pub fn toggle(w: *SettingsWindow, wanted: Section) void {
    if (w.open and w.section() == wanted) w.close() else w.show(wanted);
}

pub fn show(w: *SettingsWindow, wanted: Section) void {
    if (w.open) return w.go(wanted);
    w.visited = .init(wanted);
    w.open = true;
    w.turned();
    w.screen.openDialog(.{
        .title = "Zeno settings",
        .width = width,
        .height = height,
        .min_width = min_width,
        .min_height = min_height,
        .view = w.view orelse return,
        .theme = w.look.firstTheme(),
        .closed = .of(w, closed),
    }) catch |e| {
        w.forget();
        w.notices.warn("Couldn't open the settings", @errorName(e));
    };
}

pub fn go(w: *SettingsWindow, wanted: Section) void {
    w.visited.visit(wanted);
    w.arrived();
}

pub fn back(w: *SettingsWindow) void {
    w.visited.back();
    w.arrived();
}

pub fn forward(w: *SettingsWindow) void {
    w.visited.forward();
    w.arrived();
}

/// Opens the page something is on, and ends the search. `name` is what the
/// page calls it, or null for the page itself.
pub fn goTo(w: *SettingsWindow, wanted: Section, name: ?[]const u8) void {
    w.query.clear();
    w.go(wanted);
    w.found = name;
}

/// What the page is to bring into sight, told once.
pub fn takeFound(w: *SettingsWindow) ?[]const u8 {
    defer w.found = null;
    return w.found;
}

fn arrived(w: *SettingsWindow) void {
    w.found = null;
    w.turned();
    w.screen.redrawAll();
}

pub fn close(w: *SettingsWindow) void {
    w.forget();
    w.screen.closeDialog();
}

fn closed(w: *SettingsWindow) void {
    w.forget();
    w.screen.redraw();
}

/// A look is chosen by seeing it, also where nobody speaks.
fn turned(w: *SettingsWindow) void {
    w.player.sampleSubtitles(w.open and w.section() == .subtitles);
}

fn forget(w: *SettingsWindow) void {
    w.open = false;
    w.turned();
    w.keyboard = false;
    w.found = null;
    w.query.clear();
}
