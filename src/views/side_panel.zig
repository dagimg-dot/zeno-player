const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const picture_settings = @import("picture_settings.zig");
const playlist = @import("playlist.zig");
const shortcuts = @import("shortcuts.zig");
const subtitle_settings = @import("subtitle_settings.zig");
const theme_gallery = @import("theme_gallery.zig");

const ui = nanoui.ui;

const wide = 340;
/// The least of the video worth showing beside the panel.
const least_stage = 300;

fn width(c: *const ui.Context) f32 {
    return if (c.size.w < wide + least_stage) c.size.w else wide;
}

pub fn covers(c: *const ui.Context, s: *const State) bool {
    return s.overlay.panel != null and width(c) == c.size.w;
}

/// What the panel leaves for the video, as soon as it is asked to open or
/// close, so the video changes size once and not at every step of the slide.
pub fn stageWidth(c: *const ui.Context, s: *const State) f32 {
    return if (s.overlay.panel == null or covers(c, s)) c.size.w else c.size.w - width(c);
}

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    const open = zeno_ui.motion.reveal(c, "side-panel", s.overlay.panel != null) orelse return;
    const w = width(c);
    if (s.overlay.panel != null and !covers(c, s)) {
        // The room it slides into, which the video has already left.
        ui.key(c, "side-room");
        const room = ui.div(c).fixed().offset(c.size.w - w, 0).size(w, c.size.h).layer(4).bg(k.page);
        room.end();
    }

    ui.key(c, "side-panel");
    const panel = ui.div(c).fixed().offset(c.size.w - w * open, 0).size(w, c.size.h).layer(5).row().bg(k.page).clip();
    defer panel.end();
    _ = panel.interaction();
    _ = c.leaf(.{ .width = .{ .px = 1 }, .height = .fill, .background = k.separator }, .none, null);

    ui.key(c, @tagName(s.overlay.last_panel));
    const content = ui.div(c).column().grow().w(0).hFull();
    defer content.end();
    switch (s.overlay.last_panel) {
        .playlist => playlist.draw(c, s, k, content),
        .subtitles => subtitle_settings.draw(c, s, k),
        .picture => picture_settings.draw(c, s, k),
        .themes => theme_gallery.draw(c, s, k),
        .shortcuts => shortcuts.draw(c, s, k),
    }
}
