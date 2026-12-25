const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

const ui = nanoui.ui;
const slider = zeno_ui.slider;

const preview_width = 216;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage_width: f32) void {
    const p = s.player;
    const played: f32 = if (p.duration > 0) @floatCast(p.time / p.duration) else 0;
    ui.key(c, "seek");
    var buf: [16]u8 = undefined;
    const bar = slider.draw(c, k, .fill, 18, s.overlay.seeking orelse played, marks(c, s), .{
        .role = .slider,
        .label = "Position",
        .value = c.print("{s}", .{core.timecode.write(&buf, p.time, 0)}),
    });
    if (bar.interaction.hovered) s.overlay.under = .seek_bar;
    if (!bar.interaction.pressed) s.overlay.seek_spent = false;
    if (s.overlay.swiping()) return;
    const at = bar.pointer orelse return;
    if (p.duration <= 0 or s.overlay.seek_spent) return;

    if (bar.interaction.pressed) {
        // Keyframes while dragging, which come at once; the very frame on letting go.
        if (s.overlay.seeking != at) s.playback.drag(at * p.duration);
        s.overlay.seeking = at;
    } else if (s.overlay.seeking) |to| {
        s.playback.settle(to * p.duration);
        s.overlay.seeking = null;
    }
    // An open menu has the place where it would be.
    if (s.overlay.menuOpen()) return;
    if (bar.interaction.hovered or bar.interaction.pressed) preview(c, s, k, bar.interaction.rect.?, at, stage_width);
}

fn marks(c: *ui.Context, s: *const State) slider.Options {
    const p = s.player;
    if (p.duration <= 0) return .{};
    var ticks: std.ArrayList(f32) = .empty;
    for (p.chapters) |ch| if (ch.time > 0 and ch.time < p.duration) {
        ticks.append(c.alloc(), @floatCast(ch.time / p.duration)) catch break;
    };
    const from = p.loop.from orelse return .{ .ticks = ticks.items };
    return .{ .ticks = ticks.items, .span = .{
        .from = @floatCast(from / p.duration),
        .to = if (p.loop.to) |to| @floatCast(to / p.duration) else null,
    } };
}

fn preview(c: *ui.Context, s: *State, k: zeno_ui.Colors, bar: ui.Rect, at: f32, stage_width: f32) void {
    const seconds = at * s.player.duration;
    s.playback.previews.request(seconds);
    const picture = s.playback.previews.latest();
    const size: ui.Size = if (picture) |p| fit(p.pixels.width, p.pixels.height) else .{ .w = 64, .h = 0 };
    const pad = 4;
    const chapters = s.player.chapters;
    const chapter = if (core.Chapter.at(chapters, seconds)) |i| chapters[i].title else "";
    const line_height = 20;
    const label_height: f32 = if (chapter.len > 0) 2 * line_height + 2 else line_height + 2;
    const least: f32 = if (chapter.len > 0) 160 else 0;
    const w = @max(size.w, least) + 2 * pad;
    const h = size.h + label_height + 2 * pad;
    const x = std.math.clamp(bar.x + at * bar.w - w / 2, 8, @max(8, stage_width - w - 8));

    ui.key(c, "seek-preview");
    const box = ui.div(c).fixed().offset(x, bar.y - h - 14).size(w, h).layer(15).column().itemsCenter().p(pad)
        .rounded(zeno_ui.round.card).bg(k.panel).border(k.border).shadowMd();
    defer box.end();
    ui.access.hide(c, box.index);
    // An image rather than a texture: a texture has the whole window drawn
    // again with every frame that shows it.
    if (picture) |p| _ = ui.image(c, .{
        .key = c.print("preview-{d}", .{p.serial}),
        .source = .{ .pixels = .{ .width = p.pixels.width, .height = p.pixels.height, .bgra = p.pixels.bytes, .stride = p.pixels.stride() } },
        .box = size,
        .radius = zeno_ui.round.control,
    });
    const words = ui.div(c).column().wFull().px(6).h(label_height).center();
    defer words.end();
    if (chapter.len > 0) ui.text(c, chapter, .{ .size = zeno_ui.text_size.body, .color = k.secondary, .truncate = .ellipsis });
    var buf: [16]u8 = undefined;
    ui.text(c, c.print("{s}", .{core.timecode.write(&buf, seconds, s.player.duration)}), .{ .size = zeno_ui.text_size.body, .weight = .medium, .tabular = true, .color = k.text });
}

fn fit(width: u32, height: u32) ui.Size {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    const scale = preview_width / @max(w, h);
    return .{ .w = @round(w * scale), .h = @round(h * scale) };
}
