const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const controls_bar = @import("controls_bar.zig");
const playlist = @import("playlist.zig");

const ui = nanoui.ui;

const wide = 340;
const edge = 1;
/// The least of the video worth showing beside the panel.
const least_stage = 300;

fn width(c: *const ui.Context) f32 {
    return if (c.size.w < wide + least_stage) c.size.w else wide;
}

/// The controls then stay up, below the files: there is no video to clear.
pub fn covers(c: *const ui.Context, s: *const State) bool {
    return s.overlay.playlist and width(c) == c.size.w;
}

/// What the panel leaves for the video, as soon as it is asked to open or
/// close, so the video changes size once and not at every step of the slide.
pub fn stage(c: *const ui.Context, s: *const State) ui.Rect {
    const top = s.screen.titleBar();
    const w = if (!s.overlay.playlist or covers(c, s)) c.size.w else c.size.w - width(c);
    return .{ .y = top, .w = w, .h = @max(0, c.size.h - top) };
}

/// What it has under its title and buttons, when it covers `under`.
pub fn list(under: ui.Rect) ui.Rect {
    const y = @min(playlist.header_height, under.h);
    return .{ .x = under.x, .y = under.y + y, .w = under.w, .h = under.h - y };
}

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    const open = zeno_ui.motion.reveal(c, "side-panel", s.overlay.playlist) orelse return;
    const w = width(c);
    const top = s.screen.titleBar();
    const h = @max(0, c.size.h - top);
    if (s.overlay.playlist and !covers(c, s)) {
        // The room it slides into, which the video has already left.
        ui.key(c, "side-room");
        const room = ui.div(c).fixed().offset(c.size.w - w, top).size(w, h).layer(4).bg(k.page);
        room.end();
    }

    ui.key(c, "side-panel");
    const panel = ui.div(c).fixed().offset(c.size.w - w * open, top).size(w, h).layer(5).row().bg(k.page).clip();
    defer panel.end();
    _ = panel.interaction();
    _ = c.leaf(.{ .width = .{ .px = edge }, .height = .fill, .background = k.separator }, .none, null);

    ui.key(c, "playlist");
    const content = ui.div(c).column().grow().w(0).hFull();
    defer content.end();
    const under = stage(c, s);
    const foot = if (covers(c, s) and s.player.open) under.y + under.h - controls_bar.place(under).y else 0;
    playlist.draw(c, s, k, content, w - edge, foot);
}
