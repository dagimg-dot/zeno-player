const std = @import("std");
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

/// The seek bar's middle in a window of 1180 by 700.
fn seekBarY() f32 {
    return controls_bar.place(.{ .w = 1180, .h = 700 }).y + 10 + 9;
}

test "a pointer at rest on the seek bar changes nothing, with a menu or a panel open" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
    f.state.queue.togglePause();
    for (0..4) |open| {
        f.state.overlay.track_menu = if (open == 1) .subtitle else null;
        f.state.overlay.panel = switch (open) {
            2 => .playlist,
            3 => .themes,
            else => null,
        };
        f.t.settle(1);
        const stage: f32 = if (f.state.overlay.panel == null) 1180 else 840;
        const bar = controls_bar.place(.{ .w = stage, .h = 700 });
        f.t.moveTo(bar.x + bar.w * 0.6, bar.y + 10 + 9);
        // Until its picture is there, and the message gone.
        try rest(&f, 60);
        const made = f.state.playback.previews.latest().?.serial;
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
