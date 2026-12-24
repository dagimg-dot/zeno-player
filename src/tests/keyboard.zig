const std = @import("std");
const Command = @import("zeno-app").Command;
const Fixture = @import("Fixture.zig");
const expectEqual = std.testing.expectEqual;

test "left and right seek, up and down change the volume" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();

    f.t.key(.right);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 4;
        }
    }.done);
    f.t.key(.left);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time < 2;
        }
    }.done);

    f.t.key(.down);
    f.t.key(.down);
    try expectEqual(90, f.state.memory.settings.volume);
    f.t.key(.up);
    try expectEqual(95, f.state.memory.settings.volume);
    f.t.key(.up);
    f.t.key(.up);
    try expectEqual(100, f.state.memory.settings.volume);
}

test "the number keys go to tenths of the file, and End to its last seconds" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.long}, .replace);
    f.t.typeText("5");
    try expectEqual(0, f.player.time);
    try f.wait(Fixture.playing);
    f.state.queue.togglePause();

    f.t.typeText("5");
    try expectEqual(100, @round(f.player.time));
    f.t.typeText("9");
    try expectEqual(180, @round(f.player.time));
    f.t.typeText("0");
    try expectEqual(0, f.player.time);
    f.t.key(.end);
    try expectEqual(195, @round(f.player.time));
    // Where mpv then is, not only what was asked of it.
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 194 and x.player.time < 196;
        }
    }.done);
}

test "< and > change the speed" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.typeShifted(">>");
    try expectEqual(12, f.player.speed.tenths);
    f.typeShifted("<");
    try expectEqual(11, f.player.speed.tenths);
}

test "the README names every key" {
    const a = std.testing.allocator;
    const readme = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "README.md", a, .limited(1 << 20));
    defer a.free(readme);
    for (std.enums.values(Command)) |command| {
        if (command.key().len == 0) continue;
        var buf: [16]u8 = undefined;
        const named = try std.fmt.bufPrint(&buf, "`{s}`", .{command.key()});
        if (std.mem.find(u8, readme, named) == null) {
            std.debug.print("missing: {s}\n", .{named});
            return error.KeyNotInReadme;
        }
    }
}

test "Tab moves between controls, and Space presses the one it is on" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();
    f.t.settle(0.3);
    f.t.key(.tab);
    try std.testing.expect(f.state.overlay.keyboard);
    try std.testing.expect(f.t.ctx.focus != 0);
    // Escape first puts the keyboard's mark away, and only then does more.
    f.state.overlay.playlist = true;
    f.t.key(.escape);
    try std.testing.expect(!f.state.overlay.keyboard and f.state.overlay.playlist);
    f.t.key(.escape);
    try std.testing.expect(!f.state.overlay.playlist);

    f.state.settings_window.show(.timer);
    f.settings.settle(0.3);
    // Backwards from nothing is the last one: Start timer.
    f.settings.ctx.input.shift = true;
    f.settings.key(.tab);
    f.settings.ctx.input.shift = false;
    f.settings.typeText(" ");
    try std.testing.expect(f.state.timer.running != null);
    try f.expectOption("pause", "yes");

    // A click takes the focus away, and Space is the player's again.
    try f.settings.clickText("Stop timer");
    f.settings.frame();
    try expectEqual(0, f.settings.ctx.focus);
    f.settings.typeText(" ");
    try f.expectOption("pause", "no");
}

test "a letter with Alt is not that letter" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.t.ctx.input.alt = true;
    f.t.typeText("lqu");
    f.t.ctx.input.alt = false;
    f.t.settle(0.3);
    try std.testing.expect(!f.state.overlay.playlist and !f.screen.without_window.closed and !f.state.settings_window.open);
    f.t.typeText("q");
    try std.testing.expect(f.screen.without_window.closed);
}

test "the playlist follows the keyboard, and Delete takes a file out of it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    for (3..61) |i| try f.state.queue.playlist.append(&.{try std.fmt.allocPrint(arena.allocator(), "/v/Film {d}.mkv", .{i})});
    f.state.overlay.playlist = true;
    f.t.settle(0.5);

    var seen: usize = 0;
    var last: u64 = 0;
    for (0..90) |_| {
        f.t.key(.tab);
        f.t.settle(0.1);
        const on = f.t.ctx.rects.get(f.t.ctx.focus).?;
        // Its rows are as wide as the panel lets them.
        if (on.w < 300 or on.h != 40 or f.t.ctx.focus == last) continue;
        last = f.t.ctx.focus;
        seen += 1;
        try std.testing.expect(on.y >= 56 and on.y + on.h <= 700);
        if (seen == 60) break;
    }
    try expectEqual(60, seen);
    f.t.key(.delete);
    f.t.settle(0.2);
    try expectEqual(59, f.state.queue.playlist.paths.items.len);
    try std.testing.expectEqualStrings("/v/Film 59.mkv", f.state.queue.playlist.paths.items[58]);
}

test "Escape works again after the desktop stops a file whose menu was open" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.screen.setFullScreen(true);
    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(0.3);
    f.state.playback.stop();
    f.t.settle(0.3);
    f.t.key(.escape);
    try std.testing.expect(!f.screen.isFullScreen());
}
