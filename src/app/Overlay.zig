const core = @import("zeno-core");
const nanoui = @import("nanoui");

const Overlay = @This();

pub const Panel = enum { playlist, subtitles, picture, themes, shortcuts };

panel: ?Panel = null,
/// Still shown while it slides away.
last_panel: Panel = .playlist,
track_menu: ?core.Track.Kind = null,
context_menu: bool = false,
context_at: nanoui.ui.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
/// Where the seek bar is held while dragged, 0 to 1.
seeking: ?f32 = null,
find_playing: bool = false,
keyboard: bool = false,
closing: bool = false,
/// Nothing but unlocking works, so that no stray key or click disturbs a film.
locked: bool = false,

pub fn togglePanel(o: *Overlay, panel: Panel) void {
    if (o.panel == panel) o.panel = null else o.openPanel(panel);
}

pub fn openPanel(o: *Overlay, panel: Panel) void {
    o.panel = panel;
    o.last_panel = panel;
    o.find_playing = true;
}

pub fn toggleTrackMenu(o: *Overlay, kind: core.Track.Kind) void {
    o.track_menu = if (o.track_menu == kind) null else kind;
}

pub fn openContextMenu(o: *Overlay, at: nanoui.ui.Point) void {
    o.track_menu = null;
    o.context_menu = true;
    o.context_at = .{ .x = at.x, .y = at.y, .w = 0, .h = 0 };
}

pub fn lock(o: *Overlay) void {
    o.panel = null;
    o.track_menu = null;
    o.context_menu = false;
    o.seeking = null;
    o.keyboard = false;
    o.locked = true;
}

pub fn menuOpen(o: *const Overlay) bool {
    return o.track_menu != null or o.context_menu;
}

pub fn fileOpened(o: *Overlay) void {
    o.seeking = null;
    o.track_menu = null;
    o.find_playing = true;
}
