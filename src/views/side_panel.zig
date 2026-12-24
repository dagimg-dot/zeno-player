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

pub const Slide = struct {
    /// How far the panel is in, 0 to 1.
    in: f32,
    moving: bool,
};

/// To be asked in every frame.
pub fn slide(c: *ui.Context, s: *const State) Slide {
    const target: f32 = if (s.overlay.playlist) 1 else 0;
    const in = zeno_ui.motion.value(c, "side-panel", target, zeno_ui.motion.slide);
    return .{ .in = in, .moving = in != target };
}

/// What the panel leaves for the video. It slides over it when it is to cover
/// it all.
pub fn stage(c: *const ui.Context, s: *const State, in: f32) ui.Rect {
    const top = s.screen.titleBar();
    const taken = if (width(c) == c.size.w) 0 else @round(wide * in);
    return .{ .y = top, .w = c.size.w - taken, .h = @max(0, c.size.h - top) };
}

/// What it has under its title and buttons, when it covers `under`.
pub fn list(under: ui.Rect) ui.Rect {
    const y = @min(playlist.header_height, under.h);
    return .{ .x = under.x, .y = under.y + y, .w = under.w, .h = under.h - y };
}

/// Beside `video`, or over it.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, video: ui.Rect, in: f32) void {
    const w = width(c);
    const x = if (w == c.size.w) w * (1 - in) else video.w;
    if (x >= c.size.w) return;

    ui.key(c, "side-panel");
    const panel = ui.div(c).fixed().offset(x, video.y).size(w, video.h).layer(5).row().bg(k.page).clip();
    defer panel.end();
    _ = panel.interaction();
    _ = c.leaf(.{ .width = .{ .px = edge }, .height = .fill, .background = k.separator }, .none, null);

    ui.key(c, "playlist");
    const content = ui.div(c).column().grow().w(0).hFull();
    defer content.end();
    const foot = if (covers(c, s) and s.player.open) video.y + video.h - controls_bar.place(video).y else 0;
    playlist.draw(c, s, k, content, w - edge, foot);
}
