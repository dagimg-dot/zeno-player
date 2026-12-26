const std = @import("std");
const app = @import("zeno-app");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// 130 seconds, with a chapter at 20 and a keyframe every 10. The second of its
/// two videos, 80 pixels wide, is the one to be shown.
const film = "src/tests/fixtures/unseen/film.mkv";
const silent = "src/tests/fixtures/unseen/silent.mkv";
/// Its sound is over after 4 seconds.
const short_sound = "src/tests/fixtures/unseen/short-sound.mkv";
/// 40 seconds. After 8 of them its picture changes only every 10.
const slides = "src/tests/fixtures/unseen/slides.mkv";
const cover = "src/tests/fixtures/unseen/cover.mp3";

/// Plays `path` where somebody sees it, with somewhere for its pictures to go.
fn start(f: *Fixture, path: []const u8) !void {
    try f.init(1180, 700);
    errdefer f.deinit();
    try f.watch();
    hurry(f);
    f.state.queue.open(&.{path}, .replace);
    try f.wait(Fixture.playing);
}

/// Tests draw all the time, which is more work than the film.
fn hurry(f: *Fixture) void {
    f.state.playback.alone.terms = .{ .patience = 0.1, .most_load = std.math.inf(f64), .noticed = 60, .longest_return = 60 };
}

fn hide(f: *Fixture) void {
    f.screen.without_window.unseen_for = 60;
}

fn look(f: *Fixture) void {
    f.screen.without_window.unseen_for = 0;
    f.state.playback.attend();
}

fn soundOnly(f: *Fixture) bool {
    return f.player.left_out != null;
}

fn pictured(f: *Fixture) bool {
    return f.player.left_out == null and f.player.client.hasPicture();
}

/// The picture has been back for a moment.
fn lookedAt(f: *Fixture) bool {
    const alone = &f.state.playback.alone;
    return pictured(f) and alone.back == null and alone.began == null;
}

/// Lets the film go on a little, and says whether it did.
fn goesOn(f: *Fixture) !void {
    const Later = struct {
        var from: f64 = 0;

        fn done(x: *Fixture) bool {
            return x.player.time > from + 0.3;
        }
    };
    Later.from = f.player.time;
    try f.wait(Later.done);
}

test "a film nobody sees goes on with its sound alone, and with its picture once somebody looks" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    f.screen.without_window.unseen_for = 0.09;
    try goesOn(&f);
    try expect(!soundOnly(&f));

    hide(&f);
    try f.wait(soundOnly);
    try f.expectOption("vid", "no");
    try expectEqual(.last, f.screen.without_window.picture);
    try goesOn(&f);
    try expect(!f.player.client.hasPicture());

    look(&f);
    try expectEqual(.next, f.screen.without_window.picture);
    try f.wait(pictured);
    try f.expectOption("vid", "2");
    try goesOn(&f);
}

test "the video that was shown comes back, not the file's first, turned and coloured as before" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    f.state.playback.setAdjustments(.{ .turn = .left, .brightness = 20 });
    try expectEqual(80, f.player.client.int("width"));
    hide(&f);
    try f.wait(soundOnly);
    look(&f);
    try f.wait(pictured);
    try expectEqual(80, f.player.client.int("width"));
    try f.expectOption("video-rotate", "270");
    try f.expectOption("brightness", "20.000000");
}

test "a film without sound, and music with a cover, keep their pictures out of sight" {
    for ([_][]const u8{ silent, cover }) |path| {
        var f: Fixture = undefined;
        try start(&f, path);
        defer f.deinit();
        hide(&f);
        try goesOn(&f);
        try expect(!soundOnly(&f));
        try expectEqual(.current, f.screen.without_window.picture);
        try expect(f.player.client.hasPicture());
    }
}

test "the next file starts with its picture, and plays though it has no sound" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    hurry(&f);
    f.state.queue.open(&.{ film, silent }, .replace);
    try f.wait(Fixture.playing);
    hide(&f);
    try f.wait(soundOnly);
    f.state.queue.next();
    try expectEqual(.current, f.screen.without_window.picture);
    try expect(!soundOnly(&f));
    try f.wait(Fixture.playing);
    try goesOn(&f);
    try expect(pictured(&f));
}

test "paused out of sight, the picture is there before anybody looks, and it is the right one" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    hide(&f);
    try f.wait(soundOnly);
    f.state.playback.goTo(30);
    try goesOn(&f);
    f.state.queue.setPaused(true);
    try f.wait(pictured);
    try expect(f.player.paused);
    try expect(!soundOnly(&f));
    try expect(f.player.time > 30 and f.player.time < 35);

    f.state.queue.setPaused(false);
    try f.wait(soundOnly);
}

test "paused in the moment of coming back, the picture comes all the same" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    hide(&f);
    try f.wait(soundOnly);
    f.player.client.setPaused(true);
    look(&f);
    try f.wait(pictured);
}

test "a slide that stays up long is back long before the next, paused or not" {
    for ([_]bool{ false, true }) |paused| {
        var f: Fixture = undefined;
        try start(&f, slides);
        defer f.deinit();
        f.state.playback.alone.terms.longest_return = 0.3;
        hide(&f);
        try f.wait(soundOnly);
        f.state.playback.goTo(21);
        try f.wait(struct {
            fn done(x: *Fixture) bool {
                return x.player.time > 21.3;
            }
        }.done);
        if (paused) f.player.client.setPaused(true);
        look(&f);
        try f.wait(pictured);
        try expect(f.player.time < 27);
    }
}

test "out of sight a film can be gone through, repeated and saved from" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    try f.watch();
    hurry(&f);
    f.state.queue.open(&.{film}, .replace);
    try f.wait(Fixture.playing);
    hide(&f);
    try f.wait(soundOnly);
    f.state.playback.nextChapter();
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 20.3 and x.player.time < 30;
        }
    }.done);
    f.player.setLoop(.{ .from = 30, .to = 31 });
    f.state.playback.goTo(30.7);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time >= 30 and x.player.time < 30.6;
        }
    }.done);
    try expect(soundOnly(&f));

    f.state.playback.savePicture();
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return std.mem.startsWith(u8, x.state.notices.message.slice(), "Saved");
        }
    }.done);
    try f.wait(soundOnly);
}

test "out of sight a film whose sound ends early still plays to its own end" {
    var f: Fixture = undefined;
    try start(&f, short_sound);
    defer f.deinit();
    // The files beside it are in the playlist too.
    const it = f.state.queue.playlist.current;
    hide(&f);
    try f.wait(soundOnly);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 6;
        }
    }.done);
    try expectEqual(it, f.state.queue.playlist.current);
    try expect(!f.player.ended and !f.player.paused);
}

test "a film that is most of the computer's work is made on, out of sight or not" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    f.state.playback.alone.terms.most_load = 0;
    hide(&f);
    try goesOn(&f);
    try goesOn(&f);
    try expect(!soundOnly(&f));
    try expect(f.player.client.hasPicture());
}

test "a picture that takes too long to come back has the sound wait, and is not left out again" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    f.state.playback.alone.terms.longest_return = 0;
    hide(&f);
    try f.wait(soundOnly);
    look(&f);
    try f.wait(pictured);
    hide(&f);
    try goesOn(&f);
    try goesOn(&f);
    try expect(!soundOnly(&f));
}

test "the next file comes by itself when a film nobody sees is over" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    hurry(&f);
    f.state.queue.open(&.{ film, silent }, .replace);
    try f.wait(Fixture.playing);
    hide(&f);
    try f.wait(soundOnly);
    f.state.playback.goTo(129);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.queue.playlist.current == 1 and x.player.time < 20 and Fixture.playing(x);
        }
    }.done);
    try goesOn(&f);
    try expect(pictured(&f));
}

test "left while nobody sees it, a film goes on from there the next time" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        try f.watch();
        hurry(&f);
        f.state.queue.open(&.{film}, .replace);
        try f.wait(Fixture.playing);
        hide(&f);
        try f.wait(soundOnly);
        f.state.playback.goTo(25);
        try goesOn(&f);
        try expect(soundOnly(&f));
        f.state.close();
    }
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.queue.open(&.{film}, .replace);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.duration > 0 and @abs(x.player.time - 25) < 4;
        }
    }.done);
}

test "the timer pauses a film nobody sees, with its picture there" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    f.state.timer.setPlan(.{ .minutes = 1 });
    f.state.timer.start();
    hide(&f);
    try f.wait(soundOnly);
    while (f.state.timer.running) |running| f.state.timer.look(running.looked + 10);
    try f.wait(pictured);
    try expect(f.player.paused);
}

test "locked, with the settings open and with subtitles, a film comes back as it was left" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    hurry(&f);
    f.state.queue.open(&.{ film, "src/tests/fixtures/sample.srt" }, .replace);
    try f.wait(Fixture.opened);
    f.state.settings_window.show(.timer);
    app.Command.lock.run(&f.state);
    hide(&f);
    try f.wait(soundOnly);
    f.state.playback.setAdjustments(.{ .contrast = 10 });
    look(&f);
    try f.wait(pictured);
    try expect(f.state.overlay.locked);
    try f.expectOption("contrast", "10.000000");
    try f.expectOption("sub-text", "Sample subtitle");
}

test "a picture that was missed for a moment is left out again only much later" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    f.state.playback.alone.terms.noticed = 0;
    f.state.playback.alone.terms.patience_then = 2;
    hide(&f);
    try f.wait(soundOnly);
    try goesOn(&f);
    look(&f);
    try f.wait(lookedAt);
    hide(&f);
    const hidden_at = system.clock.now(std.testing.io);
    try f.wait(soundOnly);
    try expect(system.clock.now(std.testing.io) - hidden_at >= 2);
}

/// A clock that can be put forward, as if it had gone on while the computer
/// slept.
const Clock = struct {
    var ahead: std.atomic.Value(i64) = .init(0);
    var vtable: std.Io.VTable = undefined;

    fn wind(f: *Fixture) void {
        ahead.store(0, .monotonic);
        vtable = std.testing.io.vtable.*;
        vtable.now = now;
        f.state.playback.io = .{ .userdata = std.testing.io.userdata, .vtable = &vtable };
    }

    fn now(ctx: ?*anyopaque, clock: std.Io.Clock) std.Io.Timestamp {
        const real = std.testing.io.vtable.now(ctx, clock);
        return if (clock == .cpu_process) real else real.addDuration(.fromSeconds(ahead.load(.monotonic)));
    }
};

test "a night's sleep isn't taken for a night of little work" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    Clock.wind(&f);
    f.state.playback.alone.terms = .{ .patience = 3 };
    hide(&f);
    try goesOn(&f);
    Clock.ahead.store(8 * 60 * 60, .monotonic);
    try goesOn(&f);
    try goesOn(&f);
    try expect(!soundOnly(&f));
    try expect(f.player.client.hasPicture());
}

test "a film left alone before a night's sleep comes back after it as after any other time" {
    var f: Fixture = undefined;
    try start(&f, film);
    defer f.deinit();
    Clock.wind(&f);
    hide(&f);
    try f.wait(soundOnly);
    Clock.ahead.store(8 * 60 * 60, .monotonic);
    try goesOn(&f);
    try expect(soundOnly(&f));
    look(&f);
    try f.wait(pictured);
    try expect(!f.player.needs_video and !f.state.playback.alone.missed);
    try goesOn(&f);

    // Asleep in the moment of coming back: the picture is there all the same.
    hide(&f);
    try f.wait(soundOnly);
    look(&f);
    Clock.ahead.store(16 * 60 * 60, .monotonic);
    try f.wait(pictured);
    try goesOn(&f);
}
