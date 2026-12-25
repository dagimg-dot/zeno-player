const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");

const ui = nanoui.ui;
const Typeface = core.settings.Typeface;

/// What each is called, in its file too: nanoui finds it by that.
pub const names: std.EnumArray(Typeface, []const u8) = .init(.{
    .lexend = "Lexend",
    .hanken_grotesk = "Hanken Grotesk",
});

const files: std.EnumArray(Typeface, []const u8) = .init(.{
    .lexend = @embedFile("assets/fonts/Lexend-latin.ttf"),
    .hanken_grotesk = @embedFile("assets/fonts/HankenGrotesk-latin.ttf"),
});

/// To be called before the first window opens.
pub fn register() bool {
    var all = true;
    for (files.values) |file| all = ui.registerFont(file) and all;
    return all;
}

test "every typeface is found by its name, in what Zeno brings" {
    try std.testing.expect(register());
    var db: @FieldType(@FieldType(ui.Tester, "text"), "db") = .init(std.testing.allocator, std.testing.io);
    defer db.deinit();
    for (names.values) |name| {
        const face = db.family(name, 400, false) orelse return error.NotFound;
        try std.testing.expect(db.faces.items[face].memory != null);
    }
}
