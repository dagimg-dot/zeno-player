const app = @import("zeno-app");
const nanoui = @import("nanoui");

const Command = app.Command;
const State = app.State;

pub fn draw(c: *nanoui.ui.Context, s: *State) void {
    const loop = s.player.loop;
    const commands = [_]?Command{
        .play,
        .next,
        .previous,
        .next_chapter,
        .previous_chapter,
        null,
        .slower,
        .faster,
        if (loop.active()) .loop_clear else if (loop.from != null) .loop_end else .loop_begin,
        .save_picture,
        null,
        .open_files,
        .add_subtitles,
        null,
        .playlist,
        .subtitle_settings,
        .picture_settings,
        .themes,
        .full_screen,
        .lock,
        .shortcuts,
        null,
        .quit,
    };
    var items: [commands.len]nanoui.kit.MenuItem = undefined;
    for (commands, &items) |entry, *item| item.* = if (entry) |command|
        .{ .label = command.label(s), .shortcut = command.key(), .disabled = !command.available(s) }
    else
        .{ .separator = true };

    const chosen = nanoui.kit.menu(c, "context", &s.overlay.context_menu, s.overlay.context_at, &items, .{}) orelse return;
    if (commands[chosen]) |command| command.run(s);
}
