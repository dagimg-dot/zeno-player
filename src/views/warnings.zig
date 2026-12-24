const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

const ui = nanoui.ui;
const motion = zeno_ui.motion;

const widest = 360;
const margin = 16;
const gap = 8;
const padding = 12;
const icon_size = 17;
const close_size = 24;
const between = 10;

/// In the corner of `room`, the newest on top.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, room: ui.Rect) void {
    const warnings = &s.notices.warnings;
    const w = @min(widest, room.w - 2 * margin);
    var y = room.y + margin;
    var gone: ?usize = null;
    var i = warnings.items.len;
    while (i > 0) {
        i -= 1;
        const warning = &warnings.items[i];
        const key = c.print("warning-{d}", .{warning.id});
        const fresh = warning.until == null and warning.seconds > 0;
        const left = warning.left(c.time);
        const shown = motion.value(c, key, if (warning.closed or fresh) 0 else 1, motion.quick);
        if (fresh) c.animationFrame();
        if (warning.closed and shown < 0.01) {
            gone = i;
            continue;
        }
        ui.key(c, key);
        const box = ui.div(c).fixed().offset(room.x + room.w - w - margin, y).w(w).layer(40).row().gap(between).itemsStart().p(padding)
            .rounded(zeno_ui.round.card).bg(k.panel).border(k.border).shadowMd().opacity(shown);
        defer box.end();
        const it = box.interaction();
        // While it is read, it stays.
        if (left) |seconds| if (it.hovered) {
            c.frameIn(0.5);
        } else if (seconds == 0) {
            warning.closed = true;
            c.animationFrame();
        } else c.frameIn(@floatCast(seconds));
        zeno_ui.icon.draw(c, .warning, icon_size, k.accent);
        {
            const words = ui.div(c).column().w(@max(0, w - 2 * (padding + between) - icon_size - close_size)).gap(3);
            defer words.end();
            ui.text(c, warning.title, .{ .size = zeno_ui.text_size.body, .weight = .semibold, .color = k.text, .wrap = true });
            if (warning.detail.len > 0) ui.text(c, warning.detail, .{ .size = zeno_ui.text_size.small, .color = k.secondary, .wrap = true });
        }
        if (zeno_ui.controls.iconButton(c, k, .{ .icon = .close, .label = "Close", .size = close_size, .icon_size = 14 })) warning.closed = true;
        y += (if (it.rect) |r| r.h else 64) + gap;
    }
    // One a frame is plenty.
    if (gone) |at| s.notices.forget(at);
}
