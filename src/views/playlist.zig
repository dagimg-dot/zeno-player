const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const sight = @import("sight.zig");

const ui = nanoui.ui;
const controls = zeno_ui.controls;
const drop_zone = zeno_ui.drop_zone;

pub const header_height = 56;
const list_side = 8;
const row_height = 54;
/// Of the shape the pictures are made in.
const thumbnail: ui.Size = .{ .w = 72, .h = 40 };
const number_width = 26;
const remove_side = 28;
const row_gap = 8;
const row_padding: ui.Edges = .{ .left = 6, .right = 4 };
const beside_name = row_padding.left + number_width + thumbnail.w + remove_side + 3 * row_gap + row_padding.right;

/// `box` is `width` across, and `foot` is what the controls take of its bottom.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, box: ui.Div, width: f32, foot: f32) void {
    _ = box.pb(foot);
    if (drop_zone.take(c, box)) |links| s.queue.openLinks(links, .add);
    drop_zone.hint(c, k, box, "Add to playlist");
    const count = s.queue.playlist.paths.items.len;

    header(c, s, k, count);
    if (count == 0) return empty(c, k);

    var remove: ?usize = null;
    s.queue.thumbnails.begin();
    ui.key(c, "files");
    const id = c.peekId(null);
    const first = c.nodes.items.len;
    var rows = ui.list(c, .{ .count = count, .row_height = row_height, .padding = .{ .left = list_side, .right = list_side, .bottom = 12 }, .scroll_to = toPlaying(c, s) });
    while (rows.next()) |i| if (file(c, s, k, i, width - 2 * list_side)) {
        remove = i;
    };
    sight.follow(c, id, first, row_height);
    rows.end();
    s.queue.thumbnails.finish();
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
    ui.text(c, "Drop videos, folders or links here to add them.", .{ .size = zeno_ui.text_size.body, .color = k.secondary, .wrap = true });
}

/// True when the file is to be taken out.
fn file(c: *ui.Context, s: *State, k: zeno_ui.Colors, i: usize, width: f32) bool {
    const path = s.queue.playlist.paths.items[i];
    const current = s.queue.playlist.current == i;
    const name = s.memory.names.of(path);
    const row = ui.div(c).row().wFull().h(row_height).pl(row_padding.left).pr(row_padding.right).gap(row_gap).itemsCenter().rounded(zeno_ui.round.control).control();
    defer row.end();
    _ = if (current) row.bg(k.selected) else row.hover(k.hover);
    const ink = if (current) k.selected_text else k.text;
    {
        const lead = ui.div(c).w(number_width).row().justifyCenter().itemsCenter();
        defer lead.end();
        if (current)
            zeno_ui.icon.draw(c, if (s.player.paused) .pause else .play, 15, ink)
        else
            ui.text(c, c.print("{d}", .{i + 1}), .{ .size = zeno_ui.text_size.small, .tabular = true, .color = k.tertiary });
    }
    picture(c, s, path, ink);

    const whole = lines(c, s, name, .{ .size = zeno_ui.text_size.body, .weight = if (current) .semibold else .regular, .color = ink, .truncate = .middle }, width - beside_name);

    const it = c.interact(row.index, .{ .focusable = true });
    ui.access.describe(c, row.index, .{ .label = name, .selected = current });
    if (it.hovered and !whole) _ = zeno_ui.tooltip.showWhole(row, k, name);
    // Its room is kept: names would break elsewhere under the pointer.
    const end = ui.div(c).size(remove_side, remove_side);
    const removed = it.hovered and controls.iconButton(c, k, .{ .icon = .close, .label = "Remove from playlist", .key = "Delete", .size = remove_side, .icon_size = 14 });
    end.end();
    if (it.clicked and !removed) s.queue.play(i);
    return removed or (it.focused and controls.takeKey(c, .delete));
}

/// A name in one or two lines. False when it is cut: in the middle of the
/// second, since what tells files apart is often at the end.
fn lines(c: *ui.Context, s: *State, name: []const u8, look: ui.TextStyle, width: f32) bool {
    const box = ui.div(c).column().w(width);
    defer box.end();
    // Not to be measured before its letters are there.
    if (!s.script_fonts.covers(c, name)) {
        ui.text(c, name, look);
        return true;
    }

    const wrapped = c.text.wrap(name, look, width);
    const first = if (wrapped.len > 1) wrapped[1].start else name.len;
    ui.text(c, std.mem.trimEnd(u8, name[0..first], " "), look);
    if (first < name.len) ui.text(c, name[first..], look);
    return c.text.width(name[first..], look) <= width;
}

/// The video's, in a box that is there before it.
fn picture(c: *ui.Context, s: *State, path: []const u8, ink: ui.Color) void {
    const box = ui.div(c).size(thumbnail.w, thumbnail.h).center().rounded(zeno_ui.round.small).bg(ink.alpha(0.08)).clip();
    defer box.end();
    ui.access.hide(c, box.index);
    const p = switch (s.queue.thumbnails.of(path)) {
        .picture => |p| p,
        .coming => return,
        .none => return zeno_ui.icon.draw(c, if (core.media.kindOf(path) == .audio) .audio else .film, 18, ink.alpha(0.45)),
    };
    _ = ui.image(c, .{
        .key = c.print("thumbnail-{d}", .{p.serial}),
        .source = .{ .pixels = .{ .width = p.pixels.width, .height = p.pixels.height, .bgra = p.pixels.bytes, .stride = p.pixels.stride() } },
        .box = thumbnail,
        .radius = zeno_ui.round.small,
    });
}
