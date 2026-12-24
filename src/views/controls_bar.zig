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
const inset = 14;
const gap = 2;
/// Of a button, and of whatever else is pressed here.
const button = 34;
const least_title = 120;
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

/// What a picture at `stage` has blurred, for the bar to be read over it.
pub fn blurred(k: zeno_ui.Colors, stage: ui.Rect, shown: f32) Blurred {
    return .{ .at = place(stage), .radius = radius, .strength = shown, .light = !k.dark };
}

/// `shown` is how far the bar has come in, 0 to 1.
pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, stage: ui.Rect, shown: f32) void {
    const at = place(stage);
    ui.key(c, "controls");
    const bar = ui.div(c).fixed().offset(at.x, at.y).size(at.w, at.h).layer(10).column().px(inset).pt(10).pb(8).gap(4)
        .rounded(radius).bg(k.panel.alpha(cover)).border(k.separator).opacity(shown);
    defer bar.end();
    // The bar keeps the pointer: a click between its buttons isn't the video's.
    _ = bar.interaction();
    ui.access.describe(c, bar.index, .{ .role = .group, .label = "Playback" });
    seek_bar.draw(c, s, k, stage.w);
    buttons(c, s, k, at.w - 2 * inset);
}

const Room = struct {
    left: f32,

    fn take(r: *Room, width: f32) bool {
        if (r.left < width + gap) return false;
        r.left -= width + gap;
        return true;
    }
};

const bold: ui.TextStyle = .{ .size = zeno_ui.text_size.body, .weight = .medium, .tabular = true };
const plain: ui.TextStyle = .{ .size = zeno_ui.text_size.body, .tabular = true };

fn buttons(c: *ui.Context, s: *State, k: zeno_ui.Colors, width: f32) void {
    const p = s.player;
    const time = if (s.overlay.seeking) |at| at * p.duration else p.time;
    var buf: [16]u8 = undefined;
    const now = c.print("{s}", .{core.timecode.write(&buf, time, p.duration)});
    const total = c.print("/ {s}", .{core.timecode.write(&buf, p.duration, p.duration)});
    const rate = c.print("{f}x", .{p.speed});
    const countdown = if (s.timer.running) |running| timeLeft(c, running) else "";

    // What there is room for, the most needed first. The rest have keys, and
    // are in the menu.
    var room: Room = .{ .left = width + gap };
    const always = 4 * (button + gap) + gap;
    room.left -= always + clock_inset + c.text.width(now, bold) + gap;
    const with_total = room.take(clock_gap + c.text.width(total, plain) - gap);
    const with_mute = room.take(button);
    const with_skips = s.queue.playlist.paths.items.len > 1 and room.take(2 * button + gap);
    const with_audio = p.trackCount(.audio) > 1 and room.take(button);
    const with_speed = !p.speed.isUsual() and room.take(chip_inset + c.text.width(rate, bold));
    const with_settings = room.take(button);
    const with_timer = s.timer.running != null and room.take(chip_inset + timer_icon + if (countdown.len > 0) chip_gap + c.text.width(countdown, bold) else 0);
    const with_slider = with_mute and room.take(volume.slider_width);
    const with_title = room.take(least_title);

    // Known by name: the seek preview comes and goes before it, and a menu
    // opened as it goes needs its button's place from the frame before.
    ui.key(c, "buttons");
    const row = ui.div(c).row().wFull().grow().itemsCenter().gap(gap);
    defer row.end();
    command_button.draw(c, s, k, .play, .{ .icon = if (p.paused) .play else .pause, .icon_size = 21 });
    if (with_skips) {
        command_button.draw(c, s, k, .previous, .{ .icon = .previous });
        command_button.draw(c, s, k, .next, .{ .icon = .next });
    }
    if (with_mute) volume.draw(c, s, k, with_slider);
    clock(c, k, now, if (with_total) total else "");
    if (with_speed) speed(c, s, k, rate);
    name(c, s, k, with_title);
    if (with_timer) timer(c, s, k, s.timer.running.?, countdown);

    trackButton(c, s, k, .subtitle);
    if (with_audio) trackButton(c, s, k, .audio) else if (s.overlay.track_menu == .audio) s.overlay.track_menu = null;
    command_button.draw(c, s, k, .playlist, .{ .icon = .playlist, .active = s.overlay.playlist });
    if (with_settings) command_button.draw(c, s, k, .settings, .{ .icon = .settings, .active = s.settings_window.open });
    command_button.draw(c, s, k, .full_screen, .{ .icon = if (s.screen.isFullScreen()) .windowed else .fullscreen });
}

const clock_inset = 16;
const clock_gap = 5;

fn clock(c: *ui.Context, k: zeno_ui.Colors, now: []const u8, total: []const u8) void {
    const r = ui.div(c).row().px(clock_inset / 2).gap(clock_gap).itemsCenter();
    defer r.end();
    text(c, now, bold, k.text);
    if (total.len > 0) text(c, total, plain, k.secondary);
}

fn text(c: *ui.Context, words: []const u8, style: ui.TextStyle, color: ui.Color) void {
    var look = style;
    look.color = color;
    ui.text(c, words, look);
}

const chip_inset = 16;
const chip_gap = 6;
const timer_icon = 19;

/// What is on, and can be pressed.
fn chip(c: *ui.Context, k: zeno_ui.Colors, key: []const u8) ui.Div {
    ui.key(c, key);
    return ui.div(c).row().h(button).px(chip_inset / 2).gap(chip_gap).itemsCenter().rounded(zeno_ui.round.control).hover(k.hover).control();
}

fn speed(c: *ui.Context, s: *State, k: zeno_ui.Colors, rate: []const u8) void {
    const usual: app.Command = .usual_speed;
    const b = zeno_ui.tooltip.show(c, chip(c, k, "speed"), k, usual.label(s), usual.key());
    defer b.end();
    text(c, rate, bold, k.accent);
    if (zeno_ui.controls.press(c, b, .{ .label = usual.label(s), .value = rate })) usual.run(s);
}

fn timer(c: *ui.Context, s: *State, k: zeno_ui.Colors, running: core.Timer, countdown: []const u8) void {
    const command: app.Command = .timer;
    const words = c.print("{f}", .{running});
    const b = zeno_ui.tooltip.show(c, chip(c, k, "timer"), k, words, command.key());
    defer b.end();
    zeno_ui.icon.draw(c, .timer, timer_icon, k.accent);
    if (countdown.len > 0) text(c, countdown, bold, k.accent);
    if (zeno_ui.controls.press(c, b, .{ .label = command.label(s), .value = words })) command.run(s);
}

/// Empty when it waits for a file to end.
fn timeLeft(c: *ui.Context, running: core.Timer) []const u8 {
    var buf: [16]u8 = undefined;
    var left: std.Io.Writer = .fixed(&buf);
    running.writeLeft(&left) catch {}; // It always fits.
    return c.print("{s}", .{left.buffered()});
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
