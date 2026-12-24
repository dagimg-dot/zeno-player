const std = @import("std");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn at70(f: *Fixture) bool {
    return f.player.duration > 0 and @abs(f.player.time - 70) < 3;
}

test "a video goes on from where it was left, after closing and between files" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.state.queue.open(&.{ Fixture.long, Fixture.clip }, .replace);
        const long = f.state.queue.playlist.paths.items.len - 1;
        f.state.queue.play(long);
        try f.wait(Fixture.playing);
        f.player.seekTo(70, .frame);
        try f.wait(at70);
        f.state.queue.play(0);
        try f.wait(Fixture.opened);
        try expect(f.player.time < 5);
        f.state.queue.play(long);
        try f.wait(at70);
        f.state.close();
    }
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(at70);
}

test "a video watched to its credits starts over" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.long, Fixture.clip }, .replace);
    f.state.queue.play(1);
    try f.wait(Fixture.playing);
    f.player.seekTo(70, .frame);
    try f.wait(at70);
    f.state.playback.remember();
    f.player.seekTo(195, .frame);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 190;
        }
    }.done);
    f.state.queue.play(0);
    try f.wait(Fixture.opened);
    f.state.queue.play(1);
    try f.wait(Fixture.playing);
    try expect(f.player.time < 5);
}

test "the last playlist is offered again, and Continue goes on with it" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        const cwd = try std.process.currentPathAlloc(std.testing.io, folder.arena.allocator());
        const a = folder.arena.allocator();
        f.state.queue.open(&.{ try std.fs.path.join(a, &.{ cwd, Fixture.long }), try std.fs.path.join(a, &.{ cwd, Fixture.clip }) }, .replace);
        f.state.queue.play(1);
        try f.wait(Fixture.playing);
        f.player.seekTo(70, .frame);
        try f.wait(at70);
        f.state.close();
    }
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.queue.restore();
    f.t.settle(0.5);
    try expect(!f.player.open);
    try expect(f.t.hasText("long"));
    try f.shoot("continue");
    try f.t.clickText("Continue");
    try f.wait(at70);
    try expectEqual(2, f.state.queue.playlist.paths.items.len);
}

test "with nothing remembered there is nothing to continue" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.queue.restore();
    f.t.settle(0.5);
    try expect(!f.t.hasText("Continue"));
}

test "a file that goes on from its middle is never said to be at its start" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.player.load(Fixture.long, .{ .start = 70 });
    const until = Fixture.now() + 15;
    while (Fixture.now() < until and (f.player.loading or f.player.time < 70.2)) {
        f.player.drain();
        try expect(f.player.time > 69);
        try std.testing.io.sleep(.fromMilliseconds(1), .awake);
    }
    try expect(f.player.time >= 70.2);
}
