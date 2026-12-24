const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Blurred = @import("zeno-screen").Blurred;
const command_button = @import("command_button.zig");
const seek_bar = @import("seek_bar.zig");
const track_menu = @import("track_menu.zig");
const volume = @import("volume.zig");

const ui = nanoui.ui;
const State = app.State;

const height = 84;
const margin = 12;
const radius = zeno_ui.round.large;
/// How much of the blurred video the bar covers: enough to read by over a
/// white picture.
const cover = 0.66;
/// The bar is a card in the middle, clear of the edge, that leaves most of
/// the picture's foot in sight. It only fills a stage too narrow for that.
const widest = 860;
const lifted = 32;

/// In the window, for a video at `stage`.
pub fn place(stage: ui.Rect) ui.Rect {
    const room = @max(0, stage.w - 2 * margin);
    const w = @min(room, widest);
    // Rises as room opens beside it, so resizing never makes it jump.
    const below = @min(margin + (room - w) / 2, lifted);
    return .{ .x = stage.x + (stage.w - w) / 2, .y = stage.y + stage.h - height - below, .w = w, .h = height };
}

pub fn contains(c: *const ui.Context, stage: ui.Rect) bool {
    return place(stage).contains(c.input.mouse);
}

/// Of the video's height.
pub fn topPercent(stage: ui.Rect) u8 {
    return @intFromFloat(std.math.clamp((place(stage).y - stage.y) / @max(1, stage.h) * 100, 0, 100));
}

/// `shown` is how far the bar has come in, 0 to 1.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage: ui.Rect, shown: f32) void {
    const at = place(stage);
    ui.key(c, "controls");
    const bar = ui.div(c).fixed().offset(at.x, at.y).size(at.w, at.h).layer(10).column().px(14).pt(10).pb(8).gap(4)
        .rounded(radius).bg(k.panel.alpha(cover)).border(k.separator).opacity(shown);
    defer bar.end();
    s.screen.blur(.{ .at = at, .radius = radius, .strength = shown, .light = !k.dark });
    // The bar keeps the pointer: a click between its buttons isn't the video's.
    _ = bar.interaction();
    ui.access.describe(c, bar.index, .{ .role = .group, .label = "Playback" });
    seek_bar.draw(c, s, k, stage.w);
    buttons(c, s, k, at.w);
}

/// On a narrow window the least needed go first.
fn buttons(c: *ui.Context, s: *State, k: zeno_ui.Colors, width: f32) void {
    // Known by name: the seek preview comes and goes before it, and a menu
    // opened as it goes needs its button's place from the frame before.
    ui.key(c, "buttons");
    const row = ui.div(c).row().wFull().grow().itemsCenter().gap(2);
    defer row.end();
    const p = s.player;
    command_button.draw(c, s, k, .play, .{ .icon = if (p.paused) .play else .pause, .icon_size = 21 });
    if (width > 380 and s.queue.playlist.paths.items.len > 1) {
        command_button.draw(c, s, k, .previous, .{ .icon = .previous });
        command_button.draw(c, s, k, .next, .{ .icon = .next });
    }
    if (width > 340) volume.draw(c, s, k, width > 560);
    clock(c, s, k);
    if (!p.speed.isUsual()) speed(c, s, k);
    name(c, s, k, width > 640);
    if (s.timer.running) |running| if (width > 420) timer(c, s, k, running);

    trackButton(c, s, k, .subtitle);
    if (p.trackCount(.audio) > 1) trackButton(c, s, k, .audio) else if (s.overlay.track_menu == .audio) s.overlay.track_menu = null;
    command_button.draw(c, s, k, .playlist, .{ .icon = .playlist, .active = s.overlay.playlist });
    if (width > 420) command_button.draw(c, s, k, .settings, .{ .icon = .settings, .active = s.settings_window.open });
    command_button.draw(c, s, k, .full_screen, .{ .icon = if (s.screen.isFullScreen()) .windowed else .fullscreen });
}

fn clock(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    const p = s.player;
    const time = if (s.overlay.seeking) |at| at * p.duration else p.time;
    var now: [16]u8 = undefined;
    var total: [16]u8 = undefined;
    const r = ui.div(c).row().px(8).gap(5).itemsCenter();
    defer r.end();
    ui.text(c, c.print("{s}", .{core.timecode.write(&now, time, p.duration)}), .{ .size = zeno_ui.text_size.body, .weight = .medium, .tabular = true, .color = k.text });
    ui.text(c, c.print("/ {s}", .{core.timecode.write(&total, p.duration, p.duration)}), .{ .size = zeno_ui.text_size.body, .tabular = true, .color = k.secondary });
}

fn speed(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
    const usual: app.Command = .usual_speed;
    ui.key(c, "speed");
    var b = ui.div(c).row().h(28).px(8).itemsCenter().rounded(zeno_ui.round.control).hover(k.hover).control();
    b = zeno_ui.tooltip.show(c, b, k, usual.label(s), usual.key());
    defer b.end();
    const text = c.print("{f}x", .{s.player.speed});
    ui.text(c, text, .{ .size = zeno_ui.text_size.body, .weight = .medium, .tabular = true, .color = k.accent });
    if (zeno_ui.controls.press(c, b, .{ .label = usual.label(s), .value = text })) usual.run(s);
}

fn timer(c: *ui.Context, s: *State, k: zeno_ui.Colors, running: core.Timer) void {
    const command: app.Command = .timer;
    ui.key(c, "timer");
    var b = ui.div(c).row().h(34).px(8).gap(6).itemsCenter().rounded(zeno_ui.round.control).hover(k.hover).control();
    b = zeno_ui.tooltip.show(c, b, k, c.print("{f}", .{running}), command.key());
    defer b.end();
    zeno_ui.icon.draw(c, .timer, 19, k.accent);
    var buf: [16]u8 = undefined;
    var left: std.Io.Writer = .fixed(&buf);
    running.writeLeft(&left) catch {}; // It always fits.
    if (left.end > 0) ui.text(c, c.print("{s}", .{left.buffered()}), .{ .size = zeno_ui.text_size.body, .weight = .medium, .tabular = true, .color = k.accent });
    if (zeno_ui.controls.press(c, b, .{ .label = command.label(s), .value = c.print("{f}", .{running}) })) command.run(s);
}

fn name(c: *ui.Context, s: *State, k: zeno_ui.Colors, shown: bool) void {
    ui.spacer(c);
    if (!shown) return;
    ui.text(c, s.queue.title(), .{ .size = zeno_ui.text_size.body, .color = k.secondary, .truncate = .ellipsis });
    ui.spacer(c);
}

fn trackButton(c: *ui.Context, s: *State, k: zeno_ui.Colors, kind: core.Track.Kind) void {
    const command: app.Command = switch (kind) {
        .subtitle => .next_subtitles,
        .audio => .next_audio,
    };
    ui.key(c, @tagName(kind));
    const box = ui.div(c).row();
    defer box.end();
    const pressed = zeno_ui.controls.iconButton(c, k, .{
        .icon = switch (kind) {
            .subtitle => .subtitles,
            .audio => .audio,
        },
        .label = command.label(s),
        .key = command.key(),
        .active = s.overlay.track_menu == kind,
    });
    if (pressed) s.overlay.toggleTrackMenu(kind);
    if (c.rects.get(c.node(box.index).id)) |anchor| track_menu.draw(c, s, k, kind, anchor);
}

test "the bar is a card in the middle, and fills a narrow stage" {
    for ([_]ui.Size{ .{ .w = 1280, .h = 720 }, .{ .w = 2016, .h = 1260 } }) |size| {
        const at = place(.{ .w = size.w, .h = size.h });
        try std.testing.expectEqual(widest, at.w);
        try std.testing.expectEqual(size.w - at.x - at.w, at.x);
        try std.testing.expectEqual(size.h - lifted, at.y + at.h);
    }
    const narrow = place(.{ .w = 700, .h = 480 });
    try std.testing.expectEqual(700 - 2 * margin, narrow.w);
    try std.testing.expectEqual(480 - margin, narrow.y + narrow.h);
}

test "the bar reads over any picture, in every theme" {
    const Rgba = core.themes.Rgba;
    var lib: core.themes.Library = .init(std.testing.allocator);
    defer lib.deinit();
    core.themes.builtin.addAll(&lib);
    lib.resolveAll();
    for (lib.themes.items) |*t| {
        // The brightest greys, reds, greens and yellows the blur lets
        // through, or with dark text the darkest.
        for ([_][3]f32{ .{ 1, 1, 1 }, .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 1, 0 } }) |hue| {
            const luma = 0.2126 * hue[0] + 0.7152 * hue[1] + 0.0722 * hue[2];
            var part: [3]u8 = undefined;
            for (hue, &part) |h, *to| {
                const v = h * @min(1, Blurred.brightest / luma);
                to.* = @intFromFloat(255 * if (t.dark) v else 1 - v);
            }
            const behind: Rgba = .{ .r = part[0], .g = part[1], .b = part[2] };
            const bar = t.color(.panel).withAlpha(cover).over(behind);
            errdefer std.debug.print("{s} over {any}: {d:.2} {d:.2}\n", .{ t.name, hue, Rgba.contrast(t.color(.foreground), bar), Rgba.contrast(t.color(.muted), bar) });
            try std.testing.expect(Rgba.contrast(t.color(.foreground), bar) >= 3);
            try std.testing.expect(Rgba.contrast(t.color(.muted), bar) >= 3);
        }
    }
}
