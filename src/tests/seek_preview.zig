const std = @import("std");
const FilmServer = @import("FilmServer.zig");
const Fixture = @import("Fixture.zig");
const Previews = @import("zeno-player").Previews;
const controls_bar = @import("zeno-views").controls_bar;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// Asks for the picture at `seconds` and waits for one that differs from `last`.
fn picture(p: *Previews, seconds: f64, last: u64) !u64 {
    p.request(seconds);
    const until = Fixture.now() + 5;
    while (Fixture.now() < until) {
        if (p.latest()) |made| {
            try expectEqual(320, made.pixels.width);
            const hash = std.hash.Wyhash.hash(0, made.pixels.bytes);
            if (hash != last) return hash;
        }
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NoPicture;
}

test "each moment of a file has its own picture, opaque" {
    var p: Previews = .init(std.testing.allocator, std.testing.io);
    defer p.deinit();
    try expectEqual(null, p.latest());
    // Nothing is open: nothing happens.
    p.request(1);
    p.setFile(Fixture.clip);
    const early = try picture(&p, 1, 0);
    _ = try picture(&p, 8, early);
    for (std.mem.bytesAsSlice([4]u8, p.latest().?.pixels.bytes)) |pixel| try expect(pixel[3] == 255);
    p.setFile(null);
    try expectEqual(null, p.latest());
}

test "a picture of a film on the web fetches little more than itself" {
    var server: FilmServer = undefined;
    const film = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, Fixture.clip, std.testing.allocator, .limited(1 << 20));
    defer std.testing.allocator.free(film);
    // Much more than anybody needs.
    try server.init(film, 16 << 20);
    defer server.deinit();
    var p: Previews = .init(std.testing.allocator, std.testing.io);
    defer p.deinit();
    var buf: [64]u8 = undefined;
    p.setFile(try server.link(&buf));

    _ = try picture(&p, 8, 0);
    try expect(try server.settled() < 2 << 20);
}

/// The seek bar's middle in a window of 1180 by 700.
fn seekBarY() f32 {
    return controls_bar.place(.{ .w = 1180, .h = 700 }).y + 10 + 9;
}

test "a pointer at rest on the seek bar changes nothing, with a menu or the playlist open" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
    f.state.queue.togglePause();
    for (0..3) |open| {
        f.state.overlay.track_menu = if (open == 1) .subtitle else null;
        f.state.overlay.playlist = open == 2;
        f.t.settle(1);
        const stage: f32 = if (f.state.overlay.playlist) 840 else 1180;
        const bar = controls_bar.place(.{ .w = stage, .h = 700 });
        f.t.moveTo(bar.x + bar.w * 0.6, bar.y + 10 + 9);
        const made = try lastPicture(&f);
        // Until the message is gone.
        f.t.advance(3);
        const before = try f.t.render(std.testing.allocator);
        defer std.testing.allocator.free(before.bytes);
        try rest(&f, 30);
        try std.testing.expectEqual(made, f.state.playback.previews.latest().?.serial);
        const after = try f.t.render(std.testing.allocator);
        defer std.testing.allocator.free(after.bytes);
        try expect(std.mem.eql(u8, before.bytes, after.bytes));
    }
}

/// Waits until no new one has come for a while: the file's first may come
/// before the one that was asked for.
fn lastPicture(f: *Fixture) !u64 {
    var last: u64 = 0;
    var quiet: usize = 0;
    const until = Fixture.now() + 15;
    while (Fixture.now() < until) {
        try rest(f, 1);
        const picture_now = f.state.playback.previews.latest() orelse continue;
        quiet = if (picture_now.serial == last) quiet + 1 else 0;
        last = picture_now.serial;
        if (quiet == 100) return last;
    }
    return error.NeverQuiet;
}

fn rest(f: *Fixture, frames: usize) !void {
    for (0..frames) |_| {
        try std.testing.io.sleep(.fromMilliseconds(8), .awake);
        f.player.drain();
        f.t.frame();
    }
}

test "the pointer over the seek bar shows the moment under it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();
    f.t.moveTo(590, seekBarY());
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            x.t.moveTo(590, seekBarY());
            return x.state.playback.previews.latest() != null;
        }
    }.done);
    try expect(f.t.hasText("0:05"));
    try f.shoot("seek-preview");
    f.state.overlay.track_menu = .subtitle;
    f.t.settle(1);
    try expect(f.t.hasText("Subtitle settings"));
    const time_in_preview = "0:05";
    try expectEqual(null, f.t.findText(time_in_preview));
    f.state.overlay.track_menu = null;
    f.t.settle(1);

    f.t.click(590, seekBarY());
    try std.testing.expectApproxEqAbs(5, f.player.time, 0.3);
}

test "a picture being drawn outlives the file it is of, but no longer" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const previews = &f.state.playback.previews;
    previews.setFile(Fixture.clip);
    const hash = try picture(previews, 5, 0);
    const shown = previews.latest().?.pixels.bytes;
    previews.setFile(Fixture.long);
    try expectEqual(hash, std.hash.Wyhash.hash(0, shown));
    try expectEqual(null, previews.latest());
}
