const nanoui = @import("nanoui");

const ui = nanoui.ui;

/// Keeps what Tab came to in sight, when it is among the boxes drawn since
/// the `first`, which are in the scrolled box `id`.
pub fn follow(c: *ui.Context, id: u64, first: usize, room: f32) void {
    const followed = c.state(struct { id: u64 = 0 }, "followed");
    if (followed.id == c.focus) return;
    followed.id = c.focus;
    if (c.focus == 0) return;
    for (c.nodes.items[first..]) |*node| if (node.id == c.focus) {
        if (c.rects.get(c.focus)) |rect| bring(c, id, rect, room);
        return;
    };
}

/// Scrolls the box `id` no further than it takes for all of `rect`, which is
/// in it, to be seen with `room` above and below.
pub fn bring(c: *ui.Context, id: u64, rect: ui.Rect, room: f32) void {
    const view = c.rects.get(id) orelse return;
    const above = rect.y - room - view.y;
    const below = rect.y + rect.h + room - view.y - view.h;
    const by = if (above < 0) above else if (below > 0) below else return;
    const now = c.scroll.get(id) orelse 0;
    c.scroll.put(c.gpa, id, @max(0, now + by)) catch return; // It only stays where it is.
    c.animationFrame();
}
