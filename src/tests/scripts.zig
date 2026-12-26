const std = @import("std");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const FontFolder = @import("FontFolder.zig");
const expect = std.testing.expect;

/// Whether this machine has a font for Amharic at all.
fn hasEthiopic() bool {
    var catalog: system.fonts.Catalog = .read();
    defer catalog.deinit();
    var fonts = catalog.holding('አ');
    return fonts.next() != null;
}

const names = [_][]const u8{ "/v/ድራማ ክፍል 1.mkv", "/v/የኢትዮጵያ ታሪክ 2.mkv", "/v/አዲስ አበባ ሙዚቃ.mkv", "/v/Café 日本語 фильм.mkv" };

test "names in Amharic are drawn in letters, not boxes" {
    if (!hasEthiopic()) return error.SkipZigTest;
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.state.queue.playlist.append(&names);
    f.state.overlay.togglePlaylist();
    f.t.frame();
    try f.wait(Fixture.fontsKnown);
    try f.shoot("amharic");
    for (names) |name| try expect(f.t.hasText(std.fs.path.stem(name)));
    for ("ድራማክፍልየኢትዮጵያታሪክአዲስአበባሙዚቃ".*, 0..) |_, i| {
        const text = "ድራማክፍልየኢትዮጵያታሪክአዲስአበባሙዚቃ";
        if (i % 3 != 0) continue;
        const char = try std.unicode.utf8Decode(text[i..][0..3]);
        const face = f.t.text.db.found.get(.{ .cp = char, .weight = 400 }).? orelse return error.NoFont;
        try expect(f.t.text.db.load(face).?.glyphIndex(char) != 0);
    }
}

test "a name waits blank for its font, and never holds the window up" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    // Reads the list of installed fonts.
    f.t.frame();
    try f.state.queue.playlist.append(&names);
    // Characters no font has would be searched for the longest.
    try f.state.queue.playlist.append(&.{ "/v/\u{10ffff}\u{e123}\u{e124}\u{e125}.mkv", "/v/bad \xff\xfe name.mkv" });
    f.state.overlay.togglePlaylist();
    const at = Fixture.now();
    f.t.frame();
    const first = Fixture.now() - at;
    try f.wait(Fixture.fontsKnown);
    try expect(f.t.hasText("ድራማ ክፍል 1"));
    // Half a second in a debug build on a busy machine; it was over four.
    try expect(first < 0.5);
    // nanoui never looks by itself: that opens one font after another.
    try expect(!f.t.text.db.scanned);
    try expect(f.t.text.db.loaded.count() < 15);
}

test "the settings window has the same letters, and waits as little" {
    if (!hasEthiopic()) return error.SkipZigTest;
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.installed_fonts.start();
    try f.wait(Fixture.fontsKnown);
    // The player's window knows the letter first.
    try expect(f.state.script_fonts.covers(&f.t.ctx, "ፊ"));
    f.state.settings_window.show(.timer);
    f.state.timer.setPlan(.{ .action = .sleep });
    f.state.timer.typed.getPtr(.sleep).set("ፊልም");
    f.settings.settle(0.3);
    try f.settings.clickText("ፊልም");
    f.settings.typeText("ኛ");
    f.settings.settle(0.3);
    for ([_]u21{ 'ፊ', 'ኛ' }) |char| try expect(f.settings.text.db.found.get(.{ .cp = char, .weight = 400 }).? != null);
    try expect(f.settings.text.db.loaded.count() < 15);
}

test "names in Amharic are bold in the bold of their own font" {
    var folder: Folder = .init();
    defer folder.deinit();
    const fonts: FontFolder = try .init(&folder);
    defer fonts.deinit();
    for ([_]u16{ 400, 500, 700 }) |weight| try fonts.add(.{ .name = "Fidel", .weight = weight, .varies = false, .letters = .amharic });
    // The very weight asked for, but other letters than those around it.
    try fonts.add(.{ .name = "Stranger", .weight = 600, .varies = false, .letters = .amharic });
    // Files that large are read once.
    for ([_]u16{ 400, 700 }) |weight| try fonts.add(.{ .name = "Hanzi", .weight = weight, .varies = false, .letters = .chinese });
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.installed_fonts.start();
    try f.wait(Fixture.fontsKnown);

    const cases = [_]struct { []const u8, u16, []const u8 }{
        .{ "ሀ", 300, "Fidel 400" },
        .{ "ሀ", 400, "Fidel 400" },
        .{ "ሀ", 500, "Fidel 500" },
        .{ "ሀ", 600, "Fidel 700" },
        .{ "ሀ", 700, "Fidel 700" },
        .{ "一", 400, "Hanzi 400" },
        .{ "一", 700, "Hanzi 400" },
    };
    const db = &f.t.text.db;
    for (cases) |case| {
        const text, const weight, const file = case;
        errdefer std.debug.print("{s} at {d}\n", .{ text, weight });
        try expect(f.state.script_fonts.covers(&f.t.ctx, text));
        const face = db.found.get(.{ .cp = try std.unicode.utf8Decode(text), .weight = weight }).? orelse return error.NoFont;
        try std.testing.expectEqualStrings(file, std.fs.path.stem(db.faces.items[face].path));
    }
    // The other weights wait until something is written in them.
    try expect(db.loaded.count() <= 3);
}

test "letters come from the font chosen last, in a settings window opened again too" {
    var folder: Folder = .init();
    defer folder.deinit();
    const fonts: FontFolder = try .init(&folder);
    defer fonts.deinit();
    try fonts.add(.{ .name = "Accents" });
    try fonts.add(.{ .name = "Plain", .letters = .english });
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.installed_fonts.start();
    try f.wait(Fixture.fontsKnown);

    for ([_]bool{ false, true }) |again| {
        // Where the first stood, as a real one may be.
        if (again) {
            f.settings.deinit();
            try f.openSettings();
        }
        f.state.look.setFont("Accents");
        f.dress();
        try expect(f.state.script_fonts.covers(&f.settings.ctx, "é"));
        // It has the letter itself: no other font was looked for.
        try expect(!f.settings.text.db.found.contains(.{ .cp = 'é', .weight = 400 }));

        f.state.look.setFont("Plain");
        f.dress();
        for ([_]*nanoui.ui.Tester{ &f.t, &f.settings }) |t| {
            const db = &t.text.db;
            try expect(f.state.script_fonts.covers(&t.ctx, "é"));
            const face = (db.found.get(.{ .cp = 'é', .weight = 400 }) orelse null) orelse return error.NoFont;
            try std.testing.expectEqualStrings("Accents 400", std.fs.path.stem(db.faces.items[face].path));
        }
    }
}
