const core = @import("zeno-core");
const nanoui = @import("nanoui");

const Overlay = @This();

playlist: bool = false,
track_menu: ?core.Track.Kind = null,
context_menu: bool = false,
context_at: nanoui.ui.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
/// Where the seek bar is held while dragged, 0 to 1.
seeking: ?f32 = null,
/// The bar is still held from the file before, and must not move this one.
seek_spent: bool = false,
/// Two fingers on the touchpad, from when they touch until they lift.
swipe: ?core.Swipe = null,
/// What the pointer is on, for them: set anew in every frame.
under: core.Swipe.Over = .video,
find_playing: bool = false,
keyboard: bool = false,
/// Nothing but unlocking works, so that no stray key or click disturbs a film.
locked: bool = false,

pub fn togglePlaylist(o: *Overlay) void {
    o.playlist = !o.playlist;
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
    o.playlist = false;
    o.track_menu = null;
    o.context_menu = false;
    o.seeking = null;
    o.swipe = null;
    o.keyboard = false;
    o.locked = true;
}

/// What is about an open file goes with it.
pub fn fileClosed(o: *Overlay) void {
    o.track_menu = null;
    o.seeking = null;
    o.swipe = null;
    o.locked = false;
}

/// Whether it is two fingers that hold the seek bar.
pub fn swiping(o: *const Overlay) bool {
    return o.seeking != null and if (o.swipe) |swipe| swipe.what == .seek else false;
}

pub fn menuOpen(o: *const Overlay) bool {
    return o.track_menu != null or o.context_menu;
}

pub fn fileOpened(o: *Overlay) void {
    if (o.seeking != null) o.seek_spent = true;
    if (o.swipe) |*swipe| if (swipe.what == .seek) {
        swipe.what = .nothing;
    };
    o.seeking = null;
    o.track_menu = null;
    o.find_playing = true;
}
