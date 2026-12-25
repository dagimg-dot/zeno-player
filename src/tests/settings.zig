const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "each settings key opens its section, and again closes the window" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const w = &f.state.settings_window;
    f.t.typeText("i");
    try expect(w.open and w.section() == .picture);
    // Two frames: the first only learns how wide the sliders are.
    f.settings.frame();
    f.settings.frame();
    try expect(f.settings.hasText("Brightness"));
    try f.shootSettings("picture-settings");

    // From either window, and straight from one section to the next.
    f.settings.typeText("?");
    try expect(w.open and w.section() == .shortcuts);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Full screen") and f.settings.hasText("Shift L"));
    try f.shootSettings("shortcuts");
    f.t.typeText("?");
    try expect(!w.open);

    // Where it was left.
    try expect(f.t.shortcut(.{ .key = ',', .ctrl = true }));
    try expect(w.open and w.section() == .shortcuts);
    f.settings.settle(0.3);
    try f.settings.clickText("Appearance");
    try expectEqual(.appearance, w.section());
    f.settings.key(.escape);
    try expect(!w.open);
}

test "the player's keys work in the settings window, and its Escape leaves the player alone" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.playlist = true;
    f.state.settings_window.show(.subtitles);
    f.settings.typeText(" .");
    try expectEqual(1, f.player.subtitle_delay);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.paused;
        }
    }.done);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("0.1 s"));
    f.settings.key(.escape);
    try expect(f.state.overlay.playlist);
}

test "the lock closes the settings, and keeps them closed" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.settings_window.show(.picture);
    app.Command.lock.run(&f.state);
    try expect(!f.state.settings_window.open);
    f.t.typeText("u");
    try expect(!f.state.settings_window.open);
}

test "every section fits the settings window at any size and in any font, with no name cut short" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const Window = app.SettingsWindow;
    f.state.timer.setPlan(.{ .action = .sleep });
    for (zeno_ui.fonts.names) |font| for ([_][2]f32{ .{ Window.min_width, Window.min_height }, .{ Window.width, Window.height }, .{ 1600, 1000 } }) |size| {
        f.state.look.setFont(font);
        f.dress();
        f.settings.resize(size[0], size[1]);
        for (std.enums.values(app.Section)) |section| {
            f.state.settings_window.show(section);
            f.settings.settle(0.3);
            if (section == .subtitles and size[0] == Window.min_width) try f.shootSettings("settings-smallest");
            for (f.settings.ctx.nodes.items) |n| switch (n.content) {
                .text => |text| {
                    errdefer std.debug.print("{s}, {t}, {d} wide: {s}\n", .{ font, section, size[0], text.str });
                    try expect(n.rect.x >= 0 and n.rect.x + n.rect.w <= size[0]);
                    // One says itself that a dialog follows.
                    try expect(!std.mem.endsWith(u8, text.str, "…") or std.mem.eql(u8, text.str, app.Command.open_files.label(&f.state)));
                },
                .icon, .image => try expect(n.rect.x >= 0 and n.rect.x + n.rect.w <= size[0]),
                else => {},
            };
        }
    };
}

/// To the first control of a page: past the search and every section.
const to_page = std.enums.values(app.Section).len + 2;

/// Moves the keyboard to the next control.
fn tab(f: *Fixture, times: usize) void {
    for (0..times) |_| {
        f.settings.key(.tab);
        f.settings.settle(0.2);
    }
}

test "sliders are moved with the arrows, which then leave the video alone" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.settings_window.show(.subtitles);
    f.settings.settle(0.3);
    const style = &f.state.memory.settings.subtitles;
    const size = style.size;
    tab(&f, to_page);
    f.pressInSettings(.right);
    f.pressInSettings(.up);
    try expectEqual(size + 10, style.size);
    f.pressInSettings(.left);
    try expectEqual(size + 5, style.size);
    try f.shootSettings("settings-keyboard");
    for (0..100) |_| f.pressInSettings(.down);
    try expectEqual(core.SubtitleStyle.min_size, style.size);
    try expectEqual(100, f.state.memory.settings.volume);
    try expectEqual(100, f.player.volume);
}

test "back and forward go through the sections one has been in" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const w = &f.state.settings_window;
    const left: nanoui.ui.Shortcut = .{ .key = nanoui.ui.Shortcut.left, .alt = true };
    const right: nanoui.ui.Shortcut = .{ .key = nanoui.ui.Shortcut.right, .alt = true };
    w.show(.subtitles);
    f.settings.settle(0.3);
    try f.settings.clickText("Picture");
    f.settings.settle(0.3);
    try f.settings.clickText("Appearance");
    f.settings.settle(0.3);
    // The two halves of the button.
    f.settings.click(250, 28);
    try expectEqual(.picture, w.section());
    f.settings.settle(0.3);
    f.settings.click(290, 28);
    try expectEqual(.appearance, w.section());

    // Taken even with nowhere to go: the player's Left would seek.
    for (0..3) |_| try expect(f.settings.shortcut(left));
    try expectEqual(.subtitles, w.section());
    try expect(f.settings.shortcut(right));
    try expectEqual(.picture, w.section());

    // A window opened anew has been nowhere yet.
    w.close();
    w.show(.timer);
    try expect(!w.visited.canGoBack() and !w.visited.canGoForward());
}

test "a setting is searched for, opened and lit, all from the keyboard" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    const w = &f.state.settings_window;
    w.show(.subtitles);
    f.settings.settle(0.3);
    try expect(f.settings.shortcut(.{ .key = 'f', .cmd = true }));
    f.settings.settle(0.3);
    // Letters that are shortcuts elsewhere, and "aspect" is not on the page.
    f.settings.typeText("aspect ra");
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Shape") and !f.settings.hasText("Timer"));
    try f.shootSettings("settings-search");
    f.pressInSettings(.enter);
    try expectEqual(.picture, w.section());
    try std.testing.expectEqualStrings("", w.query.text());
    f.settings.settle(0.3);
    try f.shootSettings("settings-found");
    try expect(f.settings.hasText("Timer"));

    // The player has its keys back.
    f.settings.typeText(" ");
    try f.expectOption("pause", "yes");
    // The light goes out, and with it the frames drawn for it.
    f.settings.settle(3);
    try expect(!f.settings.ctx.animating);
}

test "the arrows go through what was found, and through the sections before that" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const w = &f.state.settings_window;
    w.show(.subtitles);
    f.settings.settle(0.3);
    try f.settings.clickText("Search");
    f.settings.settle(0.3);
    f.pressInSettings(.down);
    f.pressInSettings(.down);
    try expectEqual(.timer, w.section());
    f.pressInSettings(.up);
    try expectEqual(.picture, w.section());

    f.settings.typeText("subtitles");
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Restyle ASS subtitles"));
    f.pressInSettings(.down);
    f.pressInSettings(.enter);
    try expectEqual(.subtitles, w.section());
    try expectEqual(100, f.state.memory.settings.volume);

    // Escape: the text, the field, the window.
    try f.settings.clickText("Search");
    f.settings.settle(0.3);
    f.settings.typeText("qqq");
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Nothing found"));
    try f.shootSettings("settings-nothing");
    f.pressInSettings(.escape);
    try std.testing.expectEqualStrings("", w.query.text());
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Timer") and f.settings.ctx.focus_is_text);
    f.pressInSettings(.escape);
    f.settings.settle(0.3);
    try expect(w.open and !f.settings.ctx.focus_is_text);
    f.pressInSettings(.escape);
    try expect(!w.open);
}

test "everything the search offers is brought into sight on its page" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const Window = app.SettingsWindow;
    const w = &f.state.settings_window;
    f.settings.resize(Window.min_width, Window.min_height);
    f.state.timer.setPlan(.{ .action = .sleep });
    w.show(.subtitles);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var found: usize = 0;
    for ("abcdefghijklmnopqrstuvwxyz") |letter| {
        for (try app.settings_search.find(arena.allocator(), &f.state, &.{letter})) |hit| {
            const name = hit.name orelse continue;
            w.goTo(hit.section, name);
            for (0..4) |_| f.settings.frame();
            errdefer std.debug.print("{t}: {s}\n", .{ hit.section, name });
            var in_sight = false;
            for (f.settings.ctx.nodes.items) |n| switch (n.content) {
                .text => |text| if (std.mem.eql(u8, text.str, name) and n.rect.x > 214) {
                    in_sight = in_sight or (n.rect.y >= 56 and n.rect.y + n.rect.h <= Window.min_height);
                },
                else => {},
            };
            try expect(in_sight);
            found += 1;
        }
    }
    try expect(found > std.enums.values(app.Setting).len);
}

test "every setting is found by its own name first" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.timer.setPlan(.{ .action = .sleep });
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for (std.enums.values(app.Setting)) |setting| {
        errdefer std.debug.print("{t}\n", .{setting});
        const hits = try app.settings_search.find(arena.allocator(), &f.state, setting.label());
        const hit = hits[app.settings_search.best(hits)];
        try expectEqual(setting.section(), hit.section);
        try std.testing.expectEqualStrings(setting.label(), hit.name.?);
    }
    // What comes and goes is offered only while it is there.
    f.state.timer.setPlan(.{ .when = .file });
    // The swipes are no command's, but are on the page of shortcuts.
    for ([_][]const u8{ "touchpad", "trackpad", "swipe", "fingers" }) |word| {
        const hits = try app.settings_search.find(arena.allocator(), &f.state, word);
        try expect(hits.len > 0 and hits[app.settings_search.best(hits)].section == .shortcuts);
    }
    for (try app.settings_search.find(arena.allocator(), &f.state, "sleep")) |hit| {
        if (hit.name) |name| try expect(!std.mem.eql(u8, "Command", name));
    }
}

test "a list of choices opens, and is gone through with the arrows" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.settings_window.show(.timer);
    f.settings.settle(0.3);
    try f.settings.clickText("After a while");
    f.settings.settle(0.5);
    try f.shootSettings("settings-list");
    f.pressInSettings(.down);
    f.pressInSettings(.enter);
    f.settings.settle(0.5);
    try expectEqual(.file, f.state.timer.plan().when);
    try expect(!f.settings.hasText("After a while") and !f.settings.hasText("Time"));
    try expectEqual(100, f.state.memory.settings.volume);

    // With the keyboard alone.
    tab(&f, to_page);
    f.pressInSettings(.enter);
    f.settings.settle(0.5);
    f.pressInSettings(.down);
    f.pressInSettings(.enter);
    f.settings.settle(0.5);
    try expectEqual(.playlist, f.state.timer.plan().when);
    try expect(!f.settings.hasText("After a while"));

    // Left with Tab, it closes, and the slider come to has the arrows.
    f.state.timer.setPlan(.{ .when = .time, .minutes = 30 });
    f.settings.settle(0.3);
    f.pressInSettings(.enter);
    f.settings.settle(0.5);
    try expect(f.settings.hasText("This file ends"));
    tab(&f, 1);
    f.settings.settle(0.5);
    try expect(!f.settings.hasText("This file ends"));
    f.pressInSettings(.down);
    try expectEqual(25, f.state.timer.plan().minutes);
    f.state.timer.setPlan(.{ .when = .file });
    f.settings.settle(0.3);

    // Escape closes only the list; one left open is closed when one is back.
    try f.settings.clickText("This file ends");
    f.settings.settle(0.5);
    f.pressInSettings(.escape);
    f.settings.settle(0.5);
    try expect(f.state.settings_window.open and !f.settings.hasText("After a while"));
    try f.settings.clickText("This file ends");
    f.settings.settle(0.5);
    f.state.settings_window.go(.appearance);
    f.settings.settle(0.5);
    f.state.settings_window.back();
    f.settings.settle(0.5);
    try expect(!f.settings.hasText("After a while"));
}

test "Ctrl and a comma open and close the settings, from a field too" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const w = &f.state.settings_window;
    try expect(f.t.shortcut(.{ .key = ',', .ctrl = true }));
    try expect(w.open);
    f.settings.settle(0.3);
    try expect(f.settings.shortcut(.{ .key = 'f', .ctrl = true }));
    f.settings.typeText("size");
    try expect(w.open and f.settings.ctx.focus_is_text);
    try expect(f.settings.shortcut(.{ .key = ',', .ctrl = true }));
    try expect(!w.open);
    try expect(!f.t.shortcut(.{ .key = 'n', .ctrl = true }));
}

test "the settings window is moved by any part of it that isn't a control" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.settings_window.show(.subtitles);
    f.settings.settle(0.5);
    for ([_][]const u8{ "Text", "Size", "Place and time" }) |name| try expect(moves(&f, centre(f.settings.findText(name).?)));
    // The empty end of the sidebar, and the bar at the top.
    try expect(moves(&f, .{ 100, 560 }) and moves(&f, .{ 600, 28 }));
    for ([_][]const u8{ "Search", "Serif", "Bold", "Appearance" }) |name| try expect(!moves(&f, centre(f.settings.findText(name).?)));

    // The desktop keeps the release, so an open list closes on the press.
    f.state.settings_window.go(.timer);
    f.settings.settle(0.5);
    try f.settings.clickText("After a while");
    f.settings.settle(0.5);
    try expect(f.settings.hasText("This file ends"));
    f.settings.down(600, 600);
    f.settings.settle(0.5);
    try expect(!f.settings.hasText("This file ends"));
    f.settings.up();

    f.state.settings_window.go(.subtitles);
    f.settings.settle(0.5);
    const size = f.settings.findText("Size").?;
    const number = f.settings.findText("100%").?;
    try expect(!moves(&f, .{ number.x - 100, size.y + size.h / 2 }));
    try expect(f.state.memory.settings.subtitles.size > 100);
}

/// Whether the desktop is given the button that goes down there.
fn moves(f: *Fixture, at: [2]f32) bool {
    f.settings.down(at[0], at[1]);
    f.settings.frame();
    const given = !f.settings.ctx.input.down;
    f.settings.up();
    f.settings.settle(0.3);
    return given;
}

fn centre(r: anytype) [2]f32 {
    return .{ r.x + r.w / 2, r.y + r.h / 2 };
}

test "a page is scrolled by its bar without moving the window" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.settings_window.show(.shortcuts);
    f.settings.settle(0.5);
    // It shows for a while after a scroll.
    f.settings.scroll(600, 300, -60);
    f.settings.frame();
    const ctx = &f.settings.ctx;
    var bars = ctx.scrollbars.valueIterator();
    const bar = while (bars.next()) |b| {
        if (b.track_x > ctx.size.w / 2) break b.*;
    } else return error.NoScrollBar;
    f.settings.down(bar.track_x + 5, bar.thumb_y + bar.thumb_h / 2);
    try expect(ctx.input.down and ctx.scrollbar_drag != null);
    f.settings.up();
}

test "Tab brings what it comes to into sight" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.settings_window.show(.appearance);
    f.settings.settle(0.5);
    const height = f.settings.ctx.size.h;
    var seen: usize = 0;
    for (0..60) |_| {
        f.settings.key(.tab);
        f.settings.settle(0.2);
        const on = f.settings.ctx.rects.get(f.settings.ctx.focus).?;
        try expect(on.y >= 0 and on.y + on.h <= height);
        seen += 1;
    }
    try expectEqual(60, seen);
}

test "Ctrl Z in one command doesn't bring back what was typed in the other" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.settings_window.show(.timer);
    f.state.timer.setPlan(.{ .action = .sleep });
    f.settings.settle(0.5);
    try f.settings.clickText("Leave empty to ask the system");
    f.settings.typeText("nap");
    f.state.timer.setPlan(.{ .action = .shut_down });
    f.settings.settle(0.5);
    try f.settings.clickText("Leave empty to ask the system");
    _ = f.settings.shortcut(.{ .key = 'z', .cmd = true });
    f.settings.settle(0.2);
    try std.testing.expectEqualStrings("", f.state.timer.typed.getPtr(.shut_down).text());
    try std.testing.expectEqualStrings("nap", f.state.timer.typed.getPtr(.sleep).text());
}
