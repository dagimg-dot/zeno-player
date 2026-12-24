const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

const ui = nanoui.ui;
const controls = zeno_ui.controls;

const width = 340;
const margin = 12;
/// Clear of the message in the corner above.
const from_top = 64;

/// The timer's last minute, over the video. Its buttons work while the
/// controls are locked: nobody should have to unlock them against the clock.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage: ui.Rect) void {
    const running = s.timer.running;
    const due = running != null and running.?.isLastCall();
    const shown = zeno_ui.motion.reveal(c, "last call", due) orelse return;
    // On its way out it has nothing left to say.
    const timer = if (due) running.? else return;

    const w = @min(width, @max(0, stage.w - 2 * margin));
    ui.key(c, "last call");
    const card = ui.div(c).fixed().offset((stage.w - w) / 2, stage.y + from_top).w(w).layer(12).column().p(16).gap(14).itemsCenter()
        .rounded(zeno_ui.round.large).bg(k.panel.alpha(0.96)).border(k.separator).opacity(shown);
    defer card.end();
    // The card keeps the pointer: a click beside its buttons isn't the video's.
    _ = card.interaction();
    const words = c.print("{f}", .{timer});
    ui.access.describe(c, card.index, .{ .role = .group, .label = words });
    ui.text(c, words, .{ .size = zeno_ui.text_size.title, .weight = .medium, .tabular = true, .color = k.text, .truncate = .ellipsis });

    const row = ui.div(c).row().gap(8);
    defer row.end();
    if (controls.button(c, k, "10 more minutes")) s.timer.extend();
    if (controls.button(c, k, "Cancel")) s.timer.stop();
}
