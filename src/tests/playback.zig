const std = @import("std");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const controls_bar = @import("zeno-views").controls_bar;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn openLong(f: *Fixture) !void {
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
}

test "speed goes by tenths within its limits, shows, and a click brings back the usual" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    f.t.typeText("ccccc");
    try f.expectOption("speed", "1.500000");
    f.t.settle(0.3);
    try expect(f.t.hasText("Speed 1.5x"));
    try f.shoot("speed");
    f.t.advance(3);
    try expect(!f.t.hasText("Speed 1.5x"));

    f.state.playback.setSpeed(f.player.speed.faster(1000));
    try f.expectOption("speed", "4.000000");
    f.state.playback.setSpeed(f.player.speed.faster(-1000));
    try f.expectOption("speed", "0.200000");
    f.t.typeText("z");
    try f.expectOption("speed", "1.000000");
    f.t.typeText("x");
    f.t.advance(3);
    try f.t.clickText("0.9x");
    try f.expectOption("speed", "1.000000");
}

test "keys say what they did" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    const said = struct {
        fn is(x: *Fixture, want: []const u8) !void {
            x.t.settle(0.3);
            try expect(x.t.hasText(want));
        }
    }.is;
    f.t.key(.down);
    try said(&f, "Volume 95%");
    f.t.typeText("m");
    try said(&f, "Muted");
    f.t.typeText(".");
    try said(&f, "Subtitle delay 0.1 s");
    f.t.typeText("a");
    try said(&f, "Audio: Japanese");
    f.typeShifted("n");
    try said(&f, "No chapters");
    f.state.queue.togglePause();
    f.t.key(.home);
    try said(&f, "0:00 / 0:10");
}

fn shownSubtitle(f: *Fixture) ?i64 {
    for (f.player.tracks) |t| if (t.kind == .subtitle and t.selected) return t.id;
    return null;
}

fn third(f: *Fixture) bool {
    return shownSubtitle(f) == 3;
}

fn none(f: *Fixture) bool {
    return shownSubtitle(f) == null;
}

test "S goes round the subtitles and off" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.player.selectTrack(.subtitle, 3);
    try f.wait(third);
    f.t.typeText("s");
    try f.expectOption("sid", "no");
    try std.testing.expectEqualStrings("Subtitles off", f.state.notices.message.slice());
    try f.wait(none);
    f.t.typeText("s");
    try f.expectOption("sid", "1");
    try std.testing.expectEqualStrings("Subtitles: English", f.state.notices.message.slice());
}

test "chapters are gone through, and named over the seek bar" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    try expectEqual(3, f.player.chapters.len);
    f.state.queue.togglePause();
    f.typeShifted("n");
    try expectEqual(60, f.player.time);
    try std.testing.expectEqualStrings("The middle", f.state.notices.message.slice());
    f.typeShifted("n");
    f.typeShifted("n");
    try expectEqual(130, f.player.time);
    try std.testing.expectEqualStrings("Last chapter", f.state.notices.message.slice());
    f.typeShifted("p");
    try expectEqual(60, f.player.time);
    f.state.playback.beginLoop();
    f.state.playback.goTo(100);
    f.state.playback.endLoop();

    // Until the message is gone.
    f.t.advance(3);
    f.t.moveTo(590, controls_bar.place(.{ .w = 1180, .h = 700 }).y + 10 + 9);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.playback.previews.latest() != null;
        }
    }.done);
    try expect(f.t.hasText("The middle"));
    try f.shoot("chapters");
}

test "before the first chapter there is none to go back to, and it says so" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    const own = f.player.chapters;
    defer f.player.chapters = own;
    f.player.chapters = &.{.{ .time = 60 }};
    f.state.playback.previousChapter();
    try std.testing.expectEqualStrings("No chapter before this", f.state.notices.message.slice());
}

test "a stretch repeats until it is told to stop, and only in its file" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    f.state.playback.goTo(62);
    f.t.typeText("]");
    f.state.playback.goTo(60);
    f.t.typeText("[");
    try std.testing.expectEqualStrings("Repeat 1:00 to 1:02", f.state.notices.message.slice());
    f.state.playback.setSpeed(.{ .tenths = 40 });
    // At four times the speed this goes round several times.
    const until = Fixture.now() + 2;
    var turns: usize = 0;
    var last: f64 = 60;
    while (Fixture.now() < until) {
        f.player.drain();
        const now = f.player.time;
        if (now < last - 1) turns += 1;
        last = now;
        try expect(now < 63);
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try expect(turns >= 2);
    f.t.typeText("\\");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 64;
        }
    }.done);
    f.state.playback.beginLoop();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try expectEqual(null, f.player.loop.from);
    try f.expectOption("ab-loop-a", "no");
}

test "the sound goes on when a repeat is stopped close to its end" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    try openLong(&f);
    f.state.playback.setSpeed(.{ .tenths = 40 });
    f.state.playback.goTo(60);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time >= 60 and x.player.time < 61;
        }
    }.done);
    f.player.setLoop(.{ .from = 60, .to = 64 });
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time >= 63;
        }
    }.done);
    f.t.typeText("\\");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 67;
        }
    }.done);
    var buf: [32]u8 = undefined;
    // mpv has no time for a sound that has ended.
    try expect(f.player.client.text("audio-pts", &buf).len > 0);
}

/// By mpv's own word: the player shows a new time before mpv gets there.
fn pausedAtTwenty(f: *Fixture) bool {
    var at: [32]u8 = undefined;
    var seeking: [8]u8 = undefined;
    return f.player.paused and std.mem.startsWith(u8, f.player.client.text("time-pos", &at), "20.0") and
        std.mem.eql(u8, f.player.client.text("seeking", &seeking), "no");
}

test "frames are stepped one at a time, both ways" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    try openLong(&f);
    f.state.queue.togglePause();
    f.state.playback.goTo(20);
    try f.wait(pausedAtTwenty);
    f.t.typeText("e");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            const frame = 0.5;
            return @abs(x.player.time - 20 - frame) < 0.01;
        }
    }.done);
    f.t.typeText("d");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return @abs(x.player.time - 20) < 0.01;
        }
    }.done);
    try expect(f.player.paused);
}

test "the picture shown is saved as a file" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    try f.watch();
    try openLong(&f);
    f.state.queue.togglePause();
    f.state.playback.goTo(20);
    try f.wait(pausedAtTwenty);
    f.t.typeText("k");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return std.mem.startsWith(u8, x.state.notices.message.slice(), "Saved");
        }
    }.done);
    try std.testing.expectEqualStrings("Saved in Pictures/Zeno", f.state.notices.message.slice());
    var head: [24]u8 = undefined;
    const png = try folder.tmp.dir.readFile(std.testing.io, "Pictures/Zeno/long 0-00-20.000.png", &head);
    try std.testing.expectEqualStrings("\x89PNG\r\n\x1a\n", png[0..8]);
    try expectEqual(160, std.mem.readInt(u32, png[16..20], .big));
}

test "N with Caps Lock on is still the next file, and the menu has everything" {
    var f: Fixture = undefined;
    try f.init(1180, 800);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.t.typeText("N");
    try expectEqual(1, f.state.queue.playlist.current.?);
    try f.wait(Fixture.playing);
    f.state.overlay.openContextMenu(.{ .x = 200, .y = 40 });
    f.t.settle(0.5);
    try f.shoot("menu");
    try expect(f.t.hasText("Quit"));
    try f.t.clickText("Repeat from here");
    try expect(f.player.loop.from != null);
}

test "a wheel turns the volume by steps, however finely it cuts them" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    f.state.playback.setVolume(50);
    f.t.moveTo(500, 300);
    f.t.settle(0.1);
    f.t.scroll(500, 300, 48);
    try expectEqual(55, f.player.volume);
    f.t.scroll(500, 300, -96);
    try expectEqual(45, f.player.volume);

    for ([_]usize{ 4, 8, 15 }) |parts| {
        f.state.playback.setVolume(50);
        try f.expectOption("volume", "50.000000");
        // Four notches, with time for mpv to say what it was told.
        for (0..4 * parts) |_| {
            f.t.scroll(500, 300, 48 / @as(f32, @floatFromInt(parts)));
            f.player.drain();
            try std.testing.io.sleep(.fromMilliseconds(4), .awake);
        }
        try std.testing.expectApproxEqAbs(70, f.player.volume, 0.01);
        try f.expectOption("volume", "70.000000");
    }
}

test "holding the seek bar at its end goes on to the next file, and no further" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "Show E1.mkv", "Show E2.mkv", "Show E3.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    try f.wait(Fixture.playing);

    const bar = controls_bar.place(.{ .w = 1180, .h = 700 });
    const y = bar.y + 10 + 9;
    f.t.moveTo(590, y);
    f.t.settle(0.3);
    f.t.down(590, y);
    f.t.move(bar.x + bar.w - 14, y);
    try f.wait(struct {
        fn next(x: *Fixture) bool {
            return x.state.queue.playlist.current == 1 and Fixture.playing(x);
        }
    }.next);
    try runFor(&f, 1);
    try expectEqual(1, f.state.queue.playlist.current);
    try expect(f.player.time < 5);

    // Let go, it is that file's.
    f.t.up();
    try expect(f.player.time < 5);
    f.t.click(590, y);
    try std.testing.expectApproxEqAbs(5, f.player.time, 0.5);
}

/// As the main loop would, with mpv in step with the clock.
fn runFor(f: *Fixture, seconds: f64) !void {
    const until = Fixture.now() + seconds;
    while (Fixture.now() < until) {
        f.player.drain();
        f.t.frame();
        try std.testing.io.sleep(.fromMilliseconds(10), .awake);
    }
}

test "a damaged file that claims an endless length plays as one of unknown length" {
    var folder: Folder = .init();
    defer folder.deinit();
    const path = try folder.copy(Fixture.clip, "damaged.mkv");
    const a = folder.arena.allocator();
    const bytes = try folder.tmp.dir.readFileAlloc(std.testing.io, "damaged.mkv", a, .limited(1 << 24));
    // Matroska's Duration, eight bytes long.
    const at = std.mem.indexOf(u8, bytes, &.{ 0x44, 0x89, 0x88 }).? + 3;
    std.mem.writeInt(u64, bytes[at..][0..8], @bitCast(@as(f64, 1e300)), .big);
    try folder.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "damaged.mkv", .data = bytes });

    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{path}, .replace);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return !x.player.loading and x.player.time > 0;
        }
    }.done);
    try expectEqual(0, f.player.duration);
    // To its middle, and near its end.
    f.t.typeText("5");
    f.t.key(.end);
    f.t.settle(0.5);
    try expect(f.player.open);
}

test "where Zeno's window has its own title bar, all that lies over the video starts below it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    f.state.queue.togglePause();
    f.state.overlay.playlist = true;
    const names = [_][]const u8{ "Speed 1.5x", "Playlist" };
    var before: [names.len]f32 = undefined;
    for ([_]f32{ 0, 39 }) |title_bar| {
        f.screen.without_window.title_bar = title_bar;
        f.state.notices.say("Speed 1.5x", .{});
        f.t.settle(0.5);
        for (names, &before) |name, *y| {
            const now = top(&f, name) orelse return error.NotShown;
            if (title_bar > 0) try expectEqual(y.* + title_bar, now);
            y.* = now;
        }
        // The controls stay at the foot of the window, in reach of the pointer.
        const bar = controls_bar.place(.{ .y = title_bar, .w = 840, .h = 700 - title_bar });
        try expectEqual(700, bar.y + bar.h + 12);
    }
    try f.shoot("title-bar");
}

fn top(f: *Fixture, text: []const u8) ?f32 {
    for (f.t.ctx.nodes.items) |n| {
        if (n.content == .text and std.mem.eql(u8, n.content.text.str, text)) return n.rect.y;
    }
    return null;
}

test "of a stream without a length, seeking forward still says where it goes" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
    f.state.playback.goTo(60);
    // As mpv tells of one that is live.
    f.player.duration = 0;
    f.t.key(.right);
    try expect(f.player.time >= 65);
    f.t.key(.end);
    try expect(f.player.time >= 65);
}

test "a volume changed twice while muted is heard" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
    f.state.playback.toggleMute();
    try f.expectOption("mute", "yes");
    f.state.playback.setVolume(40);
    f.state.playback.setVolume(42);
    try f.expectOption("volume", "42.000000");
    try f.expectOption("mute", "no");
}

test "a click that closes a menu does nothing else, and a double click is still full screen" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try openLong(&f);
    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(0.5);
    f.t.click(300, 200);
    f.t.settle(0.5);
    try expect(!f.state.overlay.menuOpen());
    f.t.click(300, 200);
    try f.expectOption("pause", "yes");
    f.t.click(300, 200);
    try f.expectOption("pause", "no");

    // Twice, the first of which closes the menu.
    f.state.overlay.openContextMenu(.{ .x = 600, .y = 300 });
    f.t.settle(0.5);
    f.t.click(300, 200);
    f.t.ctx.input.click_count = 2;
    f.t.ctx.pointerDown();
    f.t.frame();
    f.t.ctx.pointerUp();
    f.t.frame();
    try expect(f.screen.isFullScreen());
    try f.expectOption("pause", "no");
}
