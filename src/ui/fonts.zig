const std = @import("std");
const nanoui = @import("nanoui");

const ui = nanoui.ui;

/// Those Zeno brings, as their files call them: nanoui finds them by that.
/// The first is what is used unless another is chosen.
pub const names = [_][]const u8{ "Lexend", "Hanken Grotesk" };

const files = [names.len][]const u8{
    @embedFile("assets/fonts/Lexend-latin.ttf"),
    @embedFile("assets/fonts/HankenGrotesk-latin.ttf"),
};

/// To be called before the first window opens.
pub fn register() bool {
    var all = true;
    for (files) |file| all = ui.registerFont(file) and all;
    return all;
}

/// The one of Zeno's own called `name`.
pub fn own(name: []const u8) ?[]const u8 {
    for (names) |x| if (std.ascii.eqlIgnoreCase(x, name)) return x;
    return null;
}

test "every font Zeno brings is found by its name" {
    try std.testing.expect(register());
    var db: @FieldType(std.meta.Child(@FieldType(ui.Tester, "text")), "db") = .init(std.testing.allocator, std.testing.io);
    defer db.deinit();
    for (names) |name| {
        const face = db.family(name, 400, false) orelse return error.NotFound;
        try std.testing.expect(db.faces.items[face].memory != null);
    }
}
