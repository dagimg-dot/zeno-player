const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");

const ui = nanoui.ui;
const Command = app.Command;

const Group = struct { title: []const u8, commands: []const Command };

const groups = [_]Group{
    .{ .title = "Playback", .commands = &.{ .play, .back, .forward, .start, .finish, .next, .previous, .next_chapter, .previous_chapter } },
    .{ .title = "Speed and repeat", .commands = &.{ .slower, .faster, .usual_speed, .frame_back, .frame_forward, .loop_begin, .loop_end, .loop_clear } },
    .{ .title = "Sound and subtitles", .commands = &.{ .volume_up, .volume_down, .mute, .next_audio, .next_subtitles, .subtitles_sooner, .subtitles_later, .subtitles_on_time } },
    .{ .title = "Window", .commands = &.{ .full_screen, .lock, .playlist, .settings, .subtitle_settings, .picture_settings, .timer, .themes, .shortcuts } },
    .{ .title = "Files", .commands = &.{ .open_files, .save_picture, .quit } },
};

pub fn draw(p: Page) void {
    for (groups, 0..) |group, i| {
        var g = begin(p, group.title);
        defer g.end();
        for (group.commands) |command| row(p, &g, command.label(p.s), &.{ command.key(), command.otherKey() });
        if (i == 0) row(p, &g, "Start, 10%, 20% … 90%", &.{ "0", "–", "9" });
    }
    var g = begin(p, "In this window");
    defer g.end();
    row(p, &g, "Search", &.{"Ctrl F"});
    row(p, &g, "Back and forward", &.{ "Alt Left", "Alt Right" });
}

fn begin(p: Page, title: []const u8) zeno_ui.fields.Group {
    var g = p.group(title);
    g.row_height = 36;
    return g;
}

fn row(p: Page, g: *zeno_ui.fields.Group, label: []const u8, keys: []const []const u8) void {
    const d = g.row(label, "");
    defer d.end();
    const caps = ui.div(p.c).row().gap(4).itemsCenter();
    defer caps.end();
    for (keys) |key| {
        if (std.mem.eql(u8, key, "–")) ui.text(p.c, key, .{ .size = 12, .color = p.k.secondary }) else if (key.len > 0) zeno_ui.tooltip.keycap(p.c, p.k, key);
    }
}

test "every key is in the list, once" {
    for (std.enums.values(Command)) |command| {
        var n: usize = 0;
        for (groups) |group| n += std.mem.count(Command, group.commands, &.{command});
        errdefer std.debug.print("{t}: {d} times\n", .{ command, n });
        try std.testing.expectEqual(@intFromBool(command.key().len > 0), n);
    }
}
