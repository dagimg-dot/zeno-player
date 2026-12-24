const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const controls_bar = @import("controls_bar.zig");

const ui = nanoui.ui;

const width = 178;
const height = 44;

/// The one thing to press while the controls are locked, where they would be.
/// `shown` is how far it has come in, 0 to 1.
pub fn draw(c: *ui.Context, s: *app.State, k: zeno_ui.Colors, stage: ui.Rect, shown: f32) void {
    const command: app.Command = .lock;
    const bar = controls_bar.place(stage);
    ui.key(c, "unlock");
    const b = ui.div(c).fixed().offset((stage.w - width) / 2, bar.y + bar.h - height).size(width, height).layer(10)
        .row().center().gap(10).rounded(zeno_ui.round.card).bg(k.panel.alpha(0.96)).border(k.separator).hover(k.panel.mix(k.text, 0.08))
        .opacity(shown).control();
    defer b.end();
    zeno_ui.icon.draw(c, .lock, 17, k.text);
    ui.text(c, command.label(s), .{ .size = zeno_ui.text_size.title, .weight = .medium, .color = k.text });
    zeno_ui.tooltip.keycap(c, k, command.key());
    if (zeno_ui.controls.press(c, b, .{ .label = command.label(s) })) command.run(s);
}
