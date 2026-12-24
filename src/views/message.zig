const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

const ui = nanoui.ui;
const motion = zeno_ui.motion;

const margin = 16;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage: ui.Rect) void {
    const message = &s.notices.message;
    const left = message.left(c.time);
    if (left > 0) c.frameIn(@floatCast(left));
    const shown = motion.value(c, "message", if (left > 0) 1 else 0, motion.quick);
    if (shown < 0.01) return;

    ui.key(c, "message");
    const box = ui.div(c).fixed().offset(margin, stage.y + margin).maxW(@max(0, stage.w - 2 * margin)).h(36).layer(8).row().itemsCenter()
        .px(14).rounded(zeno_ui.round.card).bg(k.panel.alpha(0.96)).border(k.separator).opacity(shown);
    defer box.end();
    ui.text(c, message.slice(), .{ .size = zeno_ui.text_size.title, .weight = .medium, .color = k.text, .tabular = true, .truncate = .ellipsis });
}
