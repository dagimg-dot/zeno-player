const std = @import("std");
const app = @import("zeno-app");
const FilmServer = @import("FilmServer.zig");
const Fixture = @import("Fixture.zig");

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// 40 seconds of silence. It has no index at its end that would be read first.
const recording = wav: {
    const rate = 8000;
    const size = 40 * rate * 2;
    const head = "RIFF" ++ word(u32, 36 + size) ++ "WAVEfmt " ++ word(u32, 16) ++ word(u16, 1) ++ word(u16, 1) ++
        word(u32, rate) ++ word(u32, rate * 2) ++ word(u16, 2) ++ word(u16, 16) ++ "data" ++ word(u32, size);
    break :wav head.* ++ @as([size]u8, @splat(0));
};

fn word(comptime T: type, n: T) [@sizeOf(T)]u8 {
    return @bitCast(std.mem.nativeToLittle(T, n));
}

/// A recording on the web, with a song to come after it, whose connection is
/// lost when not all of it was read.
const Broken = struct {
    server: FilmServer,
    f: Fixture,

    fn init(b: *Broken) !void {
        try b.server.init(&recording, 0);
        errdefer b.server.deinit();
        b.server.holds_at = recording.len / 5;
        try b.f.init(1180, 700);
        errdefer b.f.deinit();
        var buf: [64]u8 = undefined;
        b.f.state.queue.open(&.{try b.server.link(&buf)}, .replace);
        b.f.state.queue.open(&.{Fixture.song}, .add);
        try b.f.wait(Fixture.playing);
        try expectEqual(2, b.f.state.queue.playlist.paths.items.len);
        b.f.player.setSpeed(.nearest(3));

        b.server.is_cut.store(true, .monotonic);
        try b.f.wait(isLost);
        // The try it makes at once fails as well.
        try b.f.wait(hasFailed);
    }

    fn deinit(b: *Broken) void {
        b.f.deinit();
        b.server.deinit();
    }

    fn mend(b: *Broken) void {
        b.server.holds_at = std.math.maxInt(usize);
        b.server.is_cut.store(false, .monotonic);
    }
};

fn isLost(f: *Fixture) bool {
    return f.player.lost != null;
}

fn hasFailed(f: *Fixture) bool {
    return f.player.lost.?.tries > 0 and f.player.client.atEnd();
}

fn playsOn(f: *Fixture) bool {
    return f.player.lost == null;
}

fn playsNext(f: *Fixture) bool {
    return f.state.queue.playlist.current == 1 and Fixture.playing(f);
}

test "a link waits for its connection, plays on where it was, and ends as others do" {
    var b: Broken = undefined;
    try b.init();
    defer b.deinit();
    const at = b.f.player.time;
    try expect(at > 1 and at < 9);
    try expect(!b.f.player.paused);
    try expectEqual(0, b.f.state.queue.playlist.current);
    try expectEqual(at, app.desktop.facts(&b.f.state).timeAfter(at, 5));
    b.f.state.playback.fetchAgain();
    try expect(std.mem.indexOf(u8, b.f.state.notices.message.slice(), "Trying again") != null);

    b.mend();
    try b.f.wait(hasFailed);
    b.f.state.playback.fetchAgain();
    try b.f.wait(playsOn);
    try expect(b.f.player.time > at and b.f.player.time < at + 5);
    try expectEqual(0, b.f.state.queue.playlist.current);
    b.f.state.playback.goTo(39);
    try b.f.wait(playsNext);
}

test "a link whose connection stays lost stays where it was, until it is played again" {
    var b: Broken = undefined;
    try b.init();
    defer b.deinit();
    const at = b.f.player.time;
    b.f.player.giveUp();
    try expect(b.f.player.paused);
    try expectEqual(1, b.f.state.notices.warnings.items.len);
    try expectEqual(0, b.f.state.queue.playlist.current);

    b.mend();
    b.f.state.queue.togglePause();
    try b.f.wait(playsOn);
    try expect(!b.f.player.paused);
    try expect(b.f.player.time > at and b.f.player.time < at + 5);
}

test "a link can be paused and moved while its connection is lost" {
    var b: Broken = undefined;
    try b.init();
    defer b.deinit();
    b.f.state.queue.togglePause();
    try expect(b.f.player.paused);
    b.f.state.playback.goTo(20);
    b.mend();
    try b.f.wait(isLost);
    b.f.state.queue.togglePause();
    try expect(!b.f.player.paused);
    try b.f.wait(hasPlayedOn);
    try expect(b.f.player.time > 20);
}

fn hasPlayedOn(f: *Fixture) bool {
    if (f.player.client.atEnd()) f.state.playback.fetchAgain();
    return f.player.lost == null;
}
