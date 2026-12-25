const app = @import("zeno-app");
const nanoui = @import("nanoui");

const ui = nanoui.ui;

/// Hands on what two fingers did, wherever over the video they are. `bar` is
/// how wide the seek bar is.
pub fn follow(c: *ui.Context, s: *app.State, bar: f32) void {
    // Where the fingers went, whichever way the desktop scrolls for them.
    const way: f32 = if (c.input.scroll_inverted) 1 else -1;
    if (c.input.scroll_phase != .none) app.touchpad.slide(s, .{
        .right = way * c.input.scroll.x,
        .up = -way * c.input.scroll.y,
        .lifted = c.input.scroll_phase == .ended,
        .over = s.overlay.under,
        .bar = bar,
    }, c.time);
    if (app.touchpad.settle(s, c.time)) |left| c.frameIn(@floatCast(left));
}
