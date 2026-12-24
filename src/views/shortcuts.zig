const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const panel = @import("panel.zig");

const ui = nanoui.ui;
const Command = app.Command;

const Group = struct { title: []const u8, commands: []const Command };

const groups = [_]Group{
    .{ .title = "Playback", .commands = &.{ .play, .back, .forward, .start, .finish, .next, .previous, .next_chapter, .previous_chapter } },
    .{ .title = "Speed and repeat", .commands = &.{ .slower, .faster, .usual_speed, .frame_back, .frame_forward, .loop_begin, .loop_end, .loop_clear } },
    .{ .title = "Sound and subtitles", .commands = &.{ .volume_up, .volume_down, .mute, .next_audio, .next_subtitles, .subtitles_sooner, .subtitles_later, .subtitles_on_time } },
    .{ .title = "Window", .commands = &.{ .full_screen, .lock, .playlist, .subtitle_settings, .picture_settings, .themes, .shortcuts } },
    .{ .title = "Files", .commands = &.{ .open_files, .save_picture, .quit } },
};

pub fn draw(c: *ui.Context, s: *app.State, k: zeno_ui.Colors) void {
    panel.header(c, s, k, Command.shortcuts.label(s));
    const list = panel.beginFields(c);
    defer list.end();
    for (groups, 0..) |group, i| {
        ui.key(c, group.title);
        const box = ui.div(c).column().wFull().gap(2);
        defer box.end();
        ui.text(c, group.title, .{ .size = 12.5, .weight = .medium, .color = k.secondary });
        for (group.commands) |command| row(c, k, command.label(s), &.{ command.key(), command.otherKey() });
        if (i == 0) row(c, k, "Start, 10%, 20% … 90%", &.{ "0", "–", "9" });
    }
}

fn row(c: *ui.Context, k: zeno_ui.Colors, label: []const u8, keys: []const []const u8) void {
    const line = ui.div(c).row().wFull().h(28).gap(4).itemsCenter();
    defer line.end();
    ui.text(c, label, .{ .size = 13, .color = k.text, .truncate = .ellipsis });
    ui.spacer(c);
    for (keys) |key| {
        if (std.mem.eql(u8, key, "–")) ui.text(c, key, .{ .size = 12, .color = k.secondary }) else if (key.len > 0) zeno_ui.tooltip.keycap(c, k, key);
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
