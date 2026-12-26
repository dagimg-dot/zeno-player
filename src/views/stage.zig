const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Trouble = @import("zeno-screen").Trouble;
const side_panel = @import("side_panel.zig");

const ui = nanoui.ui;
const State = app.State;
const controls = zeno_ui.controls;
const drop_zone = zeno_ui.drop_zone;
const logo = zeno_ui.logo;
const motion = zeno_ui.motion;

/// Of the volume, for each line a wheel turns.
const wheel_percent = 5;
/// nanoui gives a line as this many points, and a touchpad's slide as it is.
const wheel_line = 48;
const logo_side = 84;
/// Below this the start screen has room for its words only.
const logo_height = 360;
/// Kept free for the bar when there are words where the video would be.
const controls_room = 100;
/// Seconds. Most files are there before it, and would only make it flash.
const patience = 0.6;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, width: f32) void {
    ui.key(c, "stage");
    const stage = ui.div(c).column().w(width).hFull().center().gap(18).wheel();
    defer stage.end();
    ui.access.describe(c, stage.index, .{ .role = .group, .label = "Video" });

    // A panel that covers the stage takes the drops itself.
    const takes_drops = !side_panel.covers(c, s) and !s.overlay.locked;
    // Before anything is drawn: it frees the names of the last playlist.
    if (takes_drops) if (drop_zone.take(c, stage)) |links| s.queue.openLinks(links, .replace);
    const searching = !s.player.open and s.queue.isOpening();
    const opening = motion.since(c, "start screen", !s.player.open and !searching);
    const loading = motion.since(c, "loading", if (s.player.open) s.player.loading else searching);
    if (opening) |seconds| {
        welcome(c, s, k, stage, seconds);
    } else {
        if (searching) page(c, s, k, stage) else pointer(c, s, stage);
        if (s.screen.trouble != null and !searching) {
            noVideo(c, k, stage, s.screen.trouble.?);
        } else if (loading) |seconds| {
            if (seconds < patience) c.frameIn(patience - seconds) else logo.busy(c, logo_side, seconds - patience);
        }
    }
    if (takes_drops) drop_zone.hint(c, k, stage, "Play");
}

const Click = struct {
    /// The button went down to close a menu, which is all it does.
    spent: bool = false,
    /// It paused or played.
    toggled: bool = false,
};

fn pointer(c: *ui.Context, s: *State, stage: ui.Div) void {
    const it = stage.interaction();
    const click = c.state(Click, "click");
    // Menus are drawn after this, and close as they are.
    if (c.input.pressed) click.spent = s.overlay.menuOpen();
    if (s.overlay.locked) {
        if (it.clicked or it.secondary_clicked) _ = app.Command.held(s);
        return;
    }
    if (it.double_clicked) {
        if (click.toggled) s.queue.togglePause();
        click.toggled = false;
        s.screen.setFullScreen(!s.screen.isFullScreen());
    } else if (it.clicked) {
        click.toggled = !click.spent;
        if (click.toggled) s.queue.togglePause();
    }
    if (it.secondary_clicked) s.overlay.openContextMenu(c.input.mouse);

    // Fingers on a touchpad are `touchpad.zig`'s.
    if (it.hovered and c.input.scroll_phase == .none and c.input.scroll.y != 0) s.playback.setVolume(s.player.volume + c.input.scroll.y / wheel_line * wheel_percent);
}

fn noVideo(c: *ui.Context, k: zeno_ui.Colors, stage: ui.Div, trouble: Trouble) void {
    _ = stage.bg(k.page);
    const words = ui.div(c).column().itemsCenter().gap(6).px(24).pb(controls_room);
    defer words.end();
    const title, const why = switch (trouble) {
        .system => .{ "Zeno can't show video on this system yet", "" },
        .desktop => .{ "Zeno can't show video on this desktop", "It lacks linux-dmabuf 3, viewporter or subsurfaces." },
        .graphics => .{ "Zeno can't show video with this graphics card", "It needs a driver with OpenGL 3.3 and GBM." },
    };
    ui.text(c, title, .{ .size = zeno_ui.text_size.title, .weight = .medium, .color = k.text, .truncate = .ellipsis });
    if (why.len > 0) ui.text(c, why, .{ .size = zeno_ui.text_size.body, .color = k.secondary, .truncate = .ellipsis });
    ui.text(c, "The sound still plays.", .{ .size = zeno_ui.text_size.body, .color = k.secondary });
}

/// What is there without a video.
fn page(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage: ui.Div) void {
    _ = stage.bg(k.page);
    if (stage.interaction().secondary_clicked) s.overlay.openContextMenu(c.input.mouse);
}

fn welcome(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage: ui.Div, seconds: f32) void {
    page(c, s, k, stage);
    const hint = "Drop videos, folders or links here";
    const last = s.queue.playlist.current != null;
    if (c.size.h >= logo_height) logo.opening(c, logo_side, seconds);
    if (last)
        ui.text(c, s.queue.title(), .{ .size = zeno_ui.text_size.title, .weight = .medium, .color = k.text, .truncate = .ellipsis })
    else
        ui.text(c, hint, .{ .size = zeno_ui.text_size.title, .weight = .medium, .color = k.secondary });
    {
        const row = ui.div(c).row().gap(10);
        defer row.end();
        if (last and controls.mainButton(c, k, "Continue")) s.queue.togglePause();
        if (if (last) controls.button(c, k, "Open files") else controls.mainButton(c, k, "Open files")) s.picker.show(.open_files);
    }
    if (last) ui.text(c, hint, .{ .size = zeno_ui.text_size.body, .color = k.secondary });
}
