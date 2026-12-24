const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");

const Command = app.Command;
const State = app.State;

pub fn handle(c: *nanoui.ui.Context, s: *State) void {
    if (c.input.pressed) s.overlay.keyboard = false;
    if (c.input.key) |key| switch (key) {
        .tab => s.overlay.keyboard = true,
        .escape => escape(s),
        else => if (Command.forKey(@tagName(key), c.input.shift)) |command| command.run(s),
    };

    for (c.input.chars, 0..) |char, i| {
        // Space presses the control the keyboard is on, when it is on one.
        if (char == ' ' and s.overlay.keyboard and c.focus != 0) continue;
        if (std.ascii.isDigit(char)) Command.goToTenth(s, char - '0');
        const name = if (char == ' ') "Space" else c.input.chars[i..][0..1];
        if (Command.forKey(name, c.input.shift)) |command| command.run(s);
    }
}

fn escape(s: *State) void {
    if (Command.held(s)) return;
    // A menu closes itself.
    if (s.overlay.menuOpen()) return;
    if (s.overlay.panel != null) s.overlay.panel = null else if (s.screen.isFullScreen()) s.screen.setFullScreen(false);
}
