const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");

const ui = nanoui.ui;
const Command = app.Command;
const State = app.State;

const width = 250;
const row_height = 30;
const padding = 6;
/// What nanoui keeps clear of the window's edge.
const edge = 6;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors) void {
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
        .open_link,
        .add_subtitles,
        null,
        .playlist,
        .timer,
        .settings,
        .full_screen,
        .lock,
        null,
        .quit,
    };
    const menu = nanoui.kit.popover(c, "context", &s.overlay.context_menu, s.overlay.context_at, .{ .width = width, .padding = padding }) orelse return;
    defer menu.end();
    const list = ui.div(c).column().wFull().maxH(@max(row_height, c.size.h - 2 * (padding + edge))).scrollY().scrollEdgeFade(10).scrollBarFades();
    defer list.end();
    var chosen: ?Command = null;
    for (commands) |entry| if (entry) |command| {
        if (row(c, s, k, command)) chosen = command;
    } else {
        const line = ui.div(c).row().wFull().py(4);
        defer line.end();
        _ = c.leaf(.{ .width = .fill, .height = .{ .px = 1 }, .background = k.separator }, .none, null);
    };
    // One on its way out can't be pressed any more.
    if (!s.overlay.context_menu) return;
    if (chosen) |command| {
        s.overlay.context_menu = false;
        command.run(s);
    }
}

fn row(c: *ui.Context, s: *State, k: zeno_ui.Colors, command: Command) bool {
    const label = command.label(s);
    const available = command.available(s);
    ui.key(c, @tagName(command));
    const r = ui.div(c).row().wFull().h(row_height).px(8).gap(12).itemsCenter().rounded(zeno_ui.round.control);
    defer r.end();
    ui.text(c, label, .{ .size = zeno_ui.text_size.body, .color = if (available) k.text else k.tertiary, .truncate = .ellipsis });
    ui.spacer(c);
    ui.text(c, command.key(), .{ .size = zeno_ui.text_size.small, .color = if (available) k.secondary else k.tertiary });
    if (!available) {
        ui.access.describe(c, r.index, .{ .label = label, .enabled = false });
        return false;
    }
    return zeno_ui.controls.press(c, r.hover(k.hover).control(), .{ .label = label });
}
