const nanoui = @import("nanoui");
const scale = @import("scale.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

/// Makes `box` take files dragged from other apps. Answers with the links
/// dropped on it in this frame.
pub fn take(c: *ui.Context, box: ui.Div) ?[]const []const u8 {
    c.acceptDrop(box.index);
    const drop = c.dropAt(box.index) orelse return null;
    return if (drop.urls.len > 0) drop.urls else null;
}

pub fn hint(c: *ui.Context, k: theme.Colors, box: ui.Div, what: []const u8) void {
    const at = c.input.drag_over orelse return;
    const r = c.rects.get(c.node(box.index).id) orelse return;
    if (!r.contains(at)) return;

    const inset = 12;
    ui.key(c, "drop-hint");
    const cover = ui.div(c).fixed().offset(r.x + inset, r.y + inset).size(r.w - 2 * inset, r.h - 2 * inset).layer(12)
        .center().rounded(scale.round.card).bg(k.page.alpha(0.85)).border(k.accent).borderW(2);
    defer cover.end();
    ui.text(c, what, .{ .size = scale.text.title, .weight = .semibold, .color = k.text });
}
