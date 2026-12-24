const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const sight = @import("sight.zig");

const ui = nanoui.ui;
const controls = zeno_ui.controls;
const drop_zone = zeno_ui.drop_zone;

pub const header_height = 56;
const row_height = 40;
/// Of a row under the pointer: its number, the button and what is between.
const beside_name = 88;

/// `foot` is what the controls take of its bottom.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, box: ui.Div, foot: f32) void {
    _ = box.pb(foot);
    if (drop_zone.take(c, box)) |links| s.queue.openLinks(links, .add);
    drop_zone.hint(c, k, box, "Add to playlist");
    const count = s.queue.playlist.paths.items.len;

    header(c, s, k, count);
    if (count == 0) return empty(c, k);

    var remove: ?usize = null;
    ui.key(c, "files");
    const id = c.peekId(null);
    const first = c.nodes.items.len;
    var rows = ui.list(c, .{ .count = count, .row_height = row_height, .padding = .{ .left = 8, .right = 8, .bottom = 12 }, .scroll_to = toPlaying(c, s) });
    while (rows.next()) |i| if (file(c, s, k, i)) {
        remove = i;
    };
    sight.follow(c, id, first, row_height);
    rows.end();
    if (remove) |i| {
        s.queue.remove(i);
        c.changed = true;
    }
}

fn header(c: *ui.Context, s: *State, k: zeno_ui.Colors, count: usize) void {
    const row = ui.div(c).row().wFull().h(header_height).pl(18).pr(10).gap(2).itemsCenter();
    defer row.end();
    ui.text(c, "Playlist", .{ .size = zeno_ui.text_size.title, .weight = .semibold, .color = k.text });
    ui.spacer(c);
    if (button(c, k, .add, "Add files", false)) s.picker.show(.add_files);
    if (button(c, k, .save, "Save playlist", count == 0)) s.picker.show(.save_playlist);
    if (button(c, k, .close, "Close", false)) s.overlay.playlist = false;
}

fn button(c: *ui.Context, k: zeno_ui.Colors, icon: zeno_ui.icon.Name, label: []const u8, disabled: bool) bool {
    return controls.iconButton(c, k, .{ .icon = icon, .label = label, .disabled = disabled, .size = 32, .icon_size = 18 });
}

/// How far to scroll the list, whose id is next, for the playing file to be
/// in the middle; null when it is in sight already or wasn't asked for.
fn toPlaying(c: *ui.Context, s: *State) ?f32 {
    if (!s.overlay.find_playing) return null;
    s.overlay.find_playing = false;
    const current = s.queue.playlist.current orelse return null;
    const id = c.peekId(null);
    const height = if (c.rects.get(id)) |r| r.h else c.size.h;
    const from = c.scroll.get(id) orelse 0;
    const top = row_height * @as(f32, @floatFromInt(current));
    if (top >= from and top + row_height <= from + height) return null;
    return @max(0, top - (height - row_height) / 2);
}

fn empty(c: *ui.Context, k: zeno_ui.Colors) void {
    const box = ui.div(c).column().wFull().grow().center().px(30);
    defer box.end();
    ui.text(c, "Drop videos or folders here to add them.", .{ .size = zeno_ui.text_size.body, .color = k.secondary, .wrap = true });
}

/// True when the file is to be taken out.
fn file(c: *ui.Context, s: *State, k: zeno_ui.Colors, i: usize) bool {
    const path = s.queue.playlist.paths.items[i];
    const current = s.queue.playlist.current == i;
    const name = core.media.title(path);
    const row = ui.div(c).row().wFull().h(row_height).pl(6).pr(4).gap(8).itemsCenter().rounded(zeno_ui.round.control).control();
    defer row.end();
    _ = if (current) row.bg(k.selected) else row.hover(k.hover);
    const ink = if (current) k.selected_text else k.text;
    {
        const lead = ui.div(c).w(26).row().justifyCenter().itemsCenter();
        defer lead.end();
        if (current)
            zeno_ui.icon.draw(c, if (s.player.paused) .pause else .play, 15, ink)
        else
            ui.text(c, c.print("{d}", .{i + 1}), .{ .size = zeno_ui.text_size.small, .tabular = true, .color = k.tertiary });
    }
    const look: ui.TextStyle = .{ .size = zeno_ui.text_size.body, .weight = if (current) .semibold else .regular, .color = ink, .truncate = .middle };
    ui.text(c, name, look);
    ui.spacer(c);

    const it = c.interact(row.index, .{ .focusable = true });
    ui.access.describe(c, row.index, .{ .label = name, .selected = current });
    if (it.hovered) if (it.rect) |r| if (c.text.width(name, look) > r.w - beside_name and s.script_fonts.covers(c, name)) {
        _ = zeno_ui.tooltip.showWhole(row, k, name);
    };
    const removed = it.hovered and controls.iconButton(c, k, .{ .icon = .close, .label = "Remove from playlist", .key = "Delete", .size = 28, .icon_size = 14 });
    if (it.clicked and !removed) s.queue.play(i);
    return removed or (it.focused and controls.takeKey(c, .delete));
}
