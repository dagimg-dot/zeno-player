const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const context_menu = @import("context_menu.zig");
const controls_bar = @import("controls_bar.zig");
const frame = @import("frame.zig");
const keys = @import("keys.zig");
const last_call = @import("last_call.zig");
const message = @import("message.zig");
const side_panel = @import("side_panel.zig");
const stage = @import("stage.zig");
const touchpad = @import("touchpad.zig");
const unlock = @import("unlock.zig");
const warnings = @import("warnings.zig");

const ui = nanoui.ui;
const State = app.State;
const motion = zeno_ui.motion;

pub fn window(s: *State, c: *ui.Context) void {
    s.frames += 1;
    s.queue.finishRemoving();
    if (!s.player.open) s.overlay.fileClosed();
    c.wants_moves = true;
    s.activity.pointer(c.input.mouse);
    const typing = keys.begin(c, &s.overlay.keyboard);
    keys.handle(c, s, typing, s.overlay.keyboard, escape);
    const k = frame.begin(c, s, s.overlay.keyboard);

    const root = ui.div(c).sizeFull();
    defer root.end();
    const slide = side_panel.slide(c, s);
    const wanted = side_panel.stage(c, s, slide.in);
    const video = s.screen.videoAt(wanted, slide.moving);
    stage.draw(c, s, k, video.w);

    const up = controlsUp(c, s, video);
    const locked = s.overlay.locked;
    const bar = motion.reveal(c, "controls", up and !locked);
    const way_out = motion.reveal(c, "unlock", up and locked);
    // A bar on its way out could still be pressed, so the lock takes it at once.
    const usable = if (locked) null else bar;
    s.overlay.under = .video;
    if (usable) |shown| controls_bar.draw(c, s, k, video, shown);
    touchpad.follow(c, s, controls_bar.place(video).w);
    s.screen.showVideo(wanted, if (usable) |shown| controls_bar.blurred(k, wanted, shown) else null);
    if (way_out != null and locked) unlock.draw(c, s, k, video, way_out.?);
    s.player.setSubtitleFloor(if (up) controls_bar.topPercent(video) else 100);
    // The playlist's title and buttons stay clear when it takes the whole window.
    const clear = if (side_panel.covers(c, s)) side_panel.list(video) else video;
    message.draw(c, s, k, clear);
    last_call.draw(c, s, k, video);
    side_panel.draw(c, s, k, video, slide.in);
    context_menu.draw(c, s, k);
    warnings.draw(c, s, k, clear);
    s.script_fonts.prepare(c);

    s.screen.hidePointer(!up and s.activity.left() == 0 and c.input.mouse.x < video.w);
    s.activity.drew(s.player, up);
    app.desktop.tell(s);
}

fn escape(s: *State) void {
    if (app.Command.held(s)) return;
    // A menu closes itself.
    if (s.overlay.menuOpen()) return;
    if (s.overlay.keyboard) {
        s.overlay.keyboard = false;
        return;
    }
    if (s.overlay.playlist) s.overlay.playlist = false else if (s.screen.isFullScreen()) s.screen.setFullScreen(false);
}

/// Whether the controls show, or while they are locked the button that unlocks
/// them: that one only when the pointer goes to where they would be.
fn controlsUp(c: *ui.Context, s: *const State, video: ui.Rect) bool {
    const p = s.player;
    if (!p.open) return false;
    const left: f32 = @floatCast(s.activity.left());
    if (left > 0) c.frameIn(@max(0.05, left));
    const over = controls_bar.contains(c, video);
    if (s.overlay.locked) return over and left > 0;

    // What is set in the other window is to be seen on the whole picture.
    const paused = p.paused and !s.settings_window.open;
    if (paused or side_panel.covers(c, s) or s.activity.pinned or s.overlay.menuOpen() or s.overlay.seeking != null) return true;
    return over or left > 0 or (s.overlay.keyboard and c.focus != 0);
}
