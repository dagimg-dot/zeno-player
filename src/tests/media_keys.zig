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
