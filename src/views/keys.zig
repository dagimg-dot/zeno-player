const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");

const Command = app.Command;
const State = app.State;

/// Before anything is drawn: `keyboard` is whether the keyboard moves the
/// focus in the window at hand. True when a field takes what is typed.
pub fn begin(c: *const nanoui.ui.Context, keyboard: *bool) bool {
    if (c.input.pressed) keyboard.* = false;
    const typing = c.focus_is_text;
    // nanoui moves the focus itself, and keeps the Tab that did it.
    if (c.keyboard_modality and c.focus != 0 and !typing) keyboard.* = true;
    return typing;
}

/// Runs the commands of the keys that nothing drawn before took.
pub fn handle(c: *nanoui.ui.Context, s: *State, typing: bool, keyboard: bool, escape: fn (s: *State) void) void {
    // With Ctrl it isn't text, so it also works in a field, which only pastes.
    if (c.input.shortcut) |pressed| if (Command.forCtrl(pressed.key)) |command| {
        if (!(typing and command == .open_link) and c.shortcut(.{ .key = pressed.key, .cmd = true })) run(s, command);
    };
    if (c.input.key) |key| switch (key) {
        .escape => if (typing) {
            c.focus = 0;
        } else escape(s),
        else => if (!typing and !c.input.alt) if (Command.forKey(@tagName(key), c.input.shift)) |command| run(s, command),
    };

    // With Alt it is a shortcut of another kind.
    if (typing or c.input.alt) return;
    for (c.input.chars, 0..) |char, i| {
        // Space presses the control the keyboard is on, when it is on one.
        if (char == ' ' and keyboard and c.focus != 0) continue;
        if (std.ascii.isDigit(char)) Command.goToTenth(s, char - '0');
        const name = if (char == ' ') "Space" else c.input.chars[i..][0..1];
        if (Command.forKey(name, c.input.shift)) |command| run(s, command);
    }
}

fn run(s: *State, command: Command) void {
    command.run(s);
    // What it did may show in the other window.
    s.screen.redrawAll();
}
