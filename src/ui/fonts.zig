const std = @import("std");
const nanoui = @import("nanoui");

const ui = nanoui.ui;

pub const family = "Lexend";

const lexend = @embedFile("assets/fonts/Lexend-latin.ttf");

/// To be called before the first window opens.
pub fn register() bool {
    return ui.registerFont(lexend);
}

test "Lexend registers" {
    try std.testing.expect(register());
}
