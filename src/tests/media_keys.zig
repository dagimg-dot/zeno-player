const std = @import("std");
const desktop = @import("zeno-app").desktop;
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn paused(f: *Fixture) bool {
    return f.player.paused;
}

fn going(f: *Fixture) bool {
    return !f.player.paused;
}

test "media keys play, pause and change files, and pausing twice stays paused" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const s = &f.state;
    s.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);

    desktop.do(s, .pause);
    desktop.do(s, .pause);
    try f.expectOption("pause", "yes");
    try f.wait(paused);
    desktop.do(s, .play);
    desktop.do(s, .play);
    try f.expectOption("pause", "no");
    try f.wait(going);
    desktop.do(s, .toggle);
    try f.wait(paused);

    desktop.do(s, .next);
    try expectEqual(1, s.queue.playlist.current);
    desktop.do(s, .next);
    try expectEqual(1, s.queue.playlist.current);
    try f.wait(Fixture.playing);
    desktop.do(s, .{ .go_to = 70 });
    try expectEqual(70, f.player.time);
    desktop.do(s, .previous);
    try expectEqual(0, s.queue.playlist.current);
}

test "the stop key goes to the start screen, from where the file goes on" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);

    desktop.do(&f.state, .stop);
    // By the news of it the screen is let go to sleep.
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.tracks.len == 0;
        }
    }.done);
    try expect(!f.player.open);
    try expect(f.t.containsText("Continue"));
    desktop.do(&f.state, .pause);
    try expect(!f.player.open);

    desktop.do(&f.state, .play);
    try expect(f.player.open);
    try f.wait(Fixture.opened);
}

test "the next file asked for while paused stays paused, but not after the end" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const s = &f.state;
    s.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    desktop.do(s, .pause);
    try f.wait(paused);
    desktop.do(s, .next);
    try expectEqual(1, s.queue.playlist.current);
    try f.wait(Fixture.playing);
    try f.expectOption("pause", "yes");
    try expectEqual(.paused, desktop.facts(s).state);

    desktop.do(s, .play);
    desktop.do(s, .{ .go_to = 199.5 });
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.ended;
        }
    }.done);
    desktop.do(s, .previous);
    try f.expectOption("pause", "no");
}

test "the desktop's panel sets volume and speed, and opens files" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const s = &f.state;
    desktop.do(s, .{ .open = .init(Fixture.long) });
    try f.wait(Fixture.playing);

    desktop.do(s, .{ .set_volume = 0.4 });
    try expectEqual(0.4, desktop.facts(s).volume);
    desktop.do(s, .{ .set_speed = 1.52 });
    try expectEqual(1.5, desktop.facts(s).speed);
    try f.expectOption("speed", "1.500000");
    s.playback.toggleMute();
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.muted;
        }
    }.done);
    try expectEqual(0, desktop.facts(s).volume);
}

test "the desktop is told a song's own name, but a video's file name" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const s = &f.state;
    // It brings the rest of its folder, of its own kind.
    s.queue.open(&.{"src/tests/fixtures/song.mp3"}, .replace);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.tags.title.len > 0;
        }
    }.done);
    var facts = desktop.facts(s);
    try std.testing.expectEqualStrings("Tizita", facts.title.slice());
    try std.testing.expectEqualStrings("A Singer", facts.artist.slice());
    try std.testing.expectEqualStrings("An Album", facts.album.slice());

    s.queue.open(&.{Fixture.clip}, .replace);
    facts = desktop.facts(s);
    try std.testing.expectEqualStrings("clip", facts.title.slice());
    try std.testing.expectEqualStrings("", facts.artist.slice());
    try std.testing.expectEqualStrings(Fixture.clip, facts.path.slice());

    // Taken out of the playlist, it plays on under its name.
    s.queue.remove(s.queue.playlist.current.?);
    s.queue.finishRemoving();
    try std.testing.expectEqualStrings("clip", desktop.facts(s).title.slice());
}

test "launchers and the desktop are told of the same files" {
    try expect(std.mem.startsWith(u8, desktop.media_types, "video/"));
    try expect(std.mem.indexOf(u8, desktop.media_types, ";audio/flac;") != null);
    try expect(std.mem.endsWith(u8, desktop.media_types, ";"));
}

test "locked, media keys change nothing either" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.lock();
    desktop.do(&f.state, .next);
    desktop.do(&f.state, .stop);
    try expect(f.player.open);
    try expectEqual(0, f.state.queue.playlist.current);
}
