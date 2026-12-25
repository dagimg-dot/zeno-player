const std = @import("std");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const zeno_ui = @import("zeno-ui");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const FontFolder = @import("FontFolder.zig");
const Window = @import("zeno-app").SettingsWindow;
const expect = std.testing.expect;

/// With the Appearance page open, and the installed fonts known.
fn start(f: *Fixture, folder: *Folder) !void {
    try f.initAt(1180, 700, try folder.home());
    errdefer f.deinit();
    f.state.installed_fonts.start();
    if (system.fonts.available) try f.wait(Fixture.fontsKnown);
    f.state.settings_window.show(.appearance);
    f.settings.settle(0.5);
}

/// One that is on this computer, not Zeno's.
fn installed(f: *Fixture) ![]const u8 {
    const all = try f.state.installed_fonts.names(f.t.ctx.alloc());
    if (all.len == zeno_ui.fonts.names.len) return error.SkipZigTest;
    return std.testing.allocator.dupe(u8, all[all.len - 1]);
}

/// What the letters of a window are read from.
fn fileOf(t: *nanoui.ui.Tester) []const u8 {
    const db = &t.text.db;
    const face = db.family(t.ctx.theme.font.?, 400, false) orelse return "";
    return if (db.faces.items[face].memory == null) db.faces.items[face].path else "Zeno's own";
}

test "any installed font is found by typing, changes both windows, and is kept" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    const name = try installed(&f);
    defer std.testing.allocator.free(name);

    try f.settings.clickText("Lexend");
    f.settings.settle(0.5);
    try f.shootSettings("fonts");
    f.settings.typeText(name);
    f.settings.settle(0.3);
    f.pressInSettings(.enter);
    f.dress();
    // It stays open, to try another.
    try f.shootSettings("fonts-installed");
    for ([_]*nanoui.ui.Tester{ &f.t, &f.settings }) |t| try expect(std.fs.path.isAbsolute(fileOf(t)));

    var saved = system.settings.load(std.testing.io, folder.arena.allocator(), try folder.home());
    try std.testing.expectEqualStrings(name, saved.settings.font.slice());

    // And back to one of Zeno's, with the pointer.
    f.pressInSettings(.escape);
    f.settings.settle(0.5);
    try f.settings.clickText(name);
    f.settings.settle(0.5);
    f.settings.typeText("hank");
    f.settings.settle(0.3);
    try f.settings.clickText("Hanken Grotesk");
    f.dress();
    for ([_]*nanoui.ui.Tester{ &f.t, &f.settings }) |t| try std.testing.expectEqualStrings("Zeno's own", fileOf(t));
    saved = system.settings.load(std.testing.io, folder.arena.allocator(), try folder.home());
    try std.testing.expectEqualStrings("Hanken Grotesk", saved.settings.font.slice());
}

test "the list of fonts fits the smallest window, in a wide font too" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    f.settings.resize(Window.min_width, Window.min_height);
    for ([_][]const u8{ "Lexend", "Adwaita Mono" }) |name| {
        f.state.look.setFont(name);
        f.dress();
        const shown = f.settings.ctx.theme.font.?;
        // Not every computer has the second.
        if (!std.mem.endsWith(u8, shown, name)) continue;
        try f.settings.clickText(name);
        f.settings.settle(0.5);
        try f.shootSettings(if (std.mem.eql(u8, name, "Lexend")) "fonts-smallest" else "fonts-smallest-wide");
        const search = f.settings.findText("Search").?;
        try expect(search.y >= 0);
        var rows: usize = 0;
        for (try f.state.installed_fonts.names(f.t.ctx.alloc())) |option| {
            const at = f.settings.findText(option) orelse continue;
            if (at.y + at.h <= Window.min_height) rows += 1;
        }
        try expect(rows >= 3);
        f.pressInSettings(.escape);
        f.settings.settle(0.5);
    }
}

test "a font that is gone leaves Zeno in its own, and stays chosen" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    f.state.look.setFont("No Such Font");
    f.dress();
    try std.testing.expectEqualStrings("Lexend", f.t.ctx.theme.font.?);
    try expect(f.settings.hasText("Lexend"));
    // It may only be away for now.
    try std.testing.expectEqualStrings("No Such Font", f.state.look.font());

    // Until Zeno's own is picked, which the list shows as chosen already.
    try f.settings.clickText("Lexend");
    f.settings.settle(0.5);
    f.pressInSettings(.enter);
    f.settings.settle(0.3);
    try std.testing.expectEqualStrings("Lexend", f.state.look.font());
}

test "the font chosen is the one Enter picks after what was typed is cleared" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    f.state.look.setFont("Hanken Grotesk");
    f.dress();
    try f.settings.clickText("Hanken Grotesk");
    f.settings.settle(0.5);
    f.settings.typeText("l");
    f.settings.settle(0.3);
    f.pressInSettings(.backspace);
    f.settings.settle(0.3);
    f.pressInSettings(.enter);
    f.settings.settle(0.3);
    try std.testing.expectEqualStrings("Hanken Grotesk", f.state.look.font());
}

test "a font that can't be drawn leaves Zeno in its own, and is not offered again" {
    var folder: Folder = .init();
    defer folder.deinit();
    const fonts: FontFolder = try .init(&folder);
    defer fonts.deinit();
    try fonts.add(.{ .name = "Broken", .letters = .disputed });
    try fonts.add(.{ .name = "Sound" });
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    try expectOffered(&f, &.{ "Broken", "Sound" });

    f.state.look.setFont("Broken");
    f.dress();
    f.dress();
    for ([_]*nanoui.ui.Tester{ &f.t, &f.settings }) |t| try std.testing.expectEqualStrings("Lexend", t.ctx.theme.font.?);
    try expectOffered(&f, &.{"Sound"});

    f.state.look.setFont("Sound");
    f.dress();
    for ([_]*nanoui.ui.Tester{ &f.t, &f.settings }) |t| try expect(std.mem.endsWith(u8, fileOf(t), "Sound 400.ttf"));
}

test "only fonts Zeno can be read in are offered" {
    var folder: Folder = .init();
    defer folder.deinit();
    const fonts: FontFolder = try .init(&folder);
    defer fonts.deinit();
    // As fonts of signs are, which draw them for the letters.
    try fonts.add(.{ .name = "Signs", .letters = .keyboard });
    // It has a regular weight, but nanoui would draw it black.
    try fonts.add(.{ .name = "Black at heart", .weight = 900 });
    // Black is all this one is.
    try fonts.add(.{ .name = "Black by choice", .weight = 900, .varies = false });
    try fonts.add(.{ .name = "Plain" });
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    try expectOffered(&f, &.{ "Black by choice", "Plain" });
}

test "a long name is seen whole where the font is chosen, in the smallest window too" {
    var folder: Folder = .init();
    defer folder.deinit();
    const fonts: FontFolder = try .init(&folder);
    defer fonts.deinit();
    const name = "Noto Sans Mono CJK HK";
    try fonts.add(.{ .name = name });
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    f.settings.resize(Window.min_width, Window.min_height);
    f.state.look.setFont(name);
    f.dress();
    try f.shootSettings("fonts-long-name");
    try expect(f.settings.hasText(name));
}

/// Besides Zeno's own.
fn expectOffered(f: *Fixture, wanted: []const []const u8) !void {
    const offered = (try f.state.installed_fonts.names(f.t.ctx.alloc()))[zeno_ui.fonts.names.len..];
    errdefer for (offered) |name| std.debug.print("offered: {s}\n", .{name});
    try std.testing.expectEqual(wanted.len, offered.len);
    for (wanted, offered) |want, name| try std.testing.expectEqualStrings(want, name);
}

test "every font offered can be drawn, and one no longer used is let go" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try start(&f, &folder);
    defer f.deinit();
    const fonts = &f.state.installed_fonts;
    const all = try fonts.names(std.testing.allocator);
    defer std.testing.allocator.free(all);
    for (all) |name| {
        errdefer std.debug.print("{s}\n", .{name});
        f.state.look.setFont(name);
        f.t.frame();
        const id = f.t.ctx.theme.font.?;
        try expect(std.mem.endsWith(u8, id, name));
        f.t.theme = f.t.ctx.theme;
        f.t.frame();
        try expect(f.t.text.db.loaded.count() < 12);
    }
}
