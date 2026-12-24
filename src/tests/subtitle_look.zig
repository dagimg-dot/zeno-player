const std = @import("std");
const core = @import("zeno-core");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "choices in the subtitle settings reach mpv, and can be reset" {
    var f: Fixture = undefined;
    try f.init(1180, 900);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.settings_window.show(.subtitles);
    f.settings.settle(0.5);
    try expect(!f.settings.hasText("Reset look"));

    try f.settings.clickText("Serif");
    try f.settings.clickText("Box");
    try f.settings.clickText("Bold");
    try f.settings.clickText("Restyle ASS subtitles");
    f.settings.settle(0.5);
    try f.shootSettings("subtitle-settings");
    try f.expectOption("sub-font", "serif");
    try f.expectOption("sub-border-style", "background-box");
    try f.expectOption("sub-bold", "yes");
    try f.expectOption("sub-ass-override", "force");

    try f.settings.clickText("Reset look");
    try f.expectOption("sub-font", "sans-serif");
    try f.expectOption("sub-ass-override", "scale");
}

test "subtitles keep their place, and rise only when the controls cover it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.tracks.setStyle(.{ .position = 40, .size = 150 });
    // The controls are up.
    f.t.settle(0.5);
    try f.expectOption("sub-pos", "40.000000");
    try f.expectOption("sub-scale", "1.500000");
    f.state.tracks.setStyle(.default);
    f.t.settle(0.5);
    try f.expectOption("sub-pos", "83.000000");
}

test "a delay is for one file" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.t.typeText("...,");
    try expectEqual(2, f.player.subtitle_delay);
    try f.expectOption("sub-delay", "0.200000");
    f.state.queue.play(0);
    try expectEqual(0, f.player.subtitle_delay);
    try f.expectOption("sub-delay", "0.000000");
}

test "a sample shows on the subtitles page, but not over a real subtitle" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(subtitled);
    f.state.settings_window.show(.subtitles);
    try f.wait(subtitled);
    try expect(!f.player.subtitle_sample.shown);

    f.state.tracks.select(.subtitle, null);
    f.player.setPaused(true);
    try f.wait(sampled);
    f.state.settings_window.go(.picture);
    try expect(!f.player.subtitle_sample.shown);
    f.state.settings_window.back();
    try expect(f.player.subtitle_sample.shown);
    f.state.settings_window.close();
    try expect(!f.player.subtitle_sample.shown);
}

test "a place low on a paused video shows, though the controls were over it" {
    var f: Fixture = undefined;
    try f.init(1280, 720);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.player.setPaused(true);
    try f.wait(stopped);
    // Long after the pointer last moved.
    f.state.activity.moved_at = -1000;
    f.t.settle(0.5);
    f.state.tracks.setStyle(.{ .position = 95 });
    try f.expectOption("sub-pos", "83.000000");
    f.state.settings_window.show(.subtitles);
    f.t.settle(0.5);
    try f.expectOption("sub-pos", "95.000000");
    f.state.settings_window.close();
    f.t.settle(0.5);
    try f.expectOption("sub-pos", "83.000000");
}

fn stopped(f: *Fixture) bool {
    return f.player.paused;
}

fn subtitled(f: *Fixture) bool {
    return f.player.subtitle_sample.real;
}

fn sampled(f: *Fixture) bool {
    return f.player.subtitle_sample.shown;
}

test "the sample is where a real subtitle is, and as large" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.watch();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.player.setPaused(true);
    f.state.tracks.addSubtitles(&.{"src/tests/fixtures/sample.srt"});
    try f.wait(hasSample);
    const real = sampleTrack(&f).?;

    // Wide, tall, and small; the video fills none of them but the first.
    for ([_][2]u32{ .{ 1280, 720 }, .{ 700, 900 }, .{ 640, 270 } }) |size| {
        var view: View = try .init(&f, size);
        defer view.deinit();
        for ([_]core.SubtitleStyle{
            .default,
            .{ .size = 250, .position = 100, .edge = .box, .bold = true },
            .{ .size = 150, .position = 40, .edge = .shadow, .font = .serif, .color = core.SubtitleStyle.palette[2].color },
            .{ .size = 60, .position = 0, .font = .mono },
        }) |style| {
            f.state.tracks.setStyle(style);
            f.state.tracks.select(.subtitle, real);
            const want = try view.text(true);
            f.state.tracks.select(.subtitle, null);
            _ = try view.text(false);
            f.player.sampleSubtitles(true);
            const got = try view.text(true);
            f.player.sampleSubtitles(false);
            _ = try view.text(false);
            for (want, got) |a, b| if (@abs(a - b) > 2) {
                std.debug.print("at {any} {any}: real {any}, sample {any}\n", .{ size, style, want, got });
                return error.NotAlike;
            };
        }
    }
}

fn hasSample(f: *Fixture) bool {
    return sampleTrack(f) != null;
}

fn sampleTrack(f: *Fixture) ?i64 {
    for (f.player.tracks) |t| if (std.mem.endsWith(u8, t.file, "sample.srt")) return t.id;
    return null;
}

/// The video's picture at one size, and what text covers of it.
const View = struct {
    f: *Fixture,
    size: [2]u32,
    plain: []align(64) u8,
    now: []align(64) u8,

    const Box = [4]i32;

    fn init(f: *Fixture, size: [2]u32) !View {
        const bytes = size[0] * size[1] * 4;
        const gpa = std.testing.allocator;
        const plain = try gpa.alignedAlloc(u8, .@"64", bytes);
        errdefer gpa.free(plain);
        var view: View = .{ .f = f, .size = size, .plain = plain, .now = try gpa.alignedAlloc(u8, .@"64", bytes) };
        errdefer gpa.free(view.now);
        f.state.tracks.select(.subtitle, null);
        const until = Fixture.now() + 15;
        while (f.player.subtitle_sample.real) {
            if (Fixture.now() > until) return error.NeverHappened;
            try view.draw(plain);
        }
        for (0..10) |_| try view.draw(plain);
        return view;
    }

    fn deinit(view: View) void {
        std.testing.allocator.free(view.plain);
        std.testing.allocator.free(view.now);
    }

    fn draw(view: *View, into: []align(64) u8) !void {
        try std.testing.io.sleep(.fromMilliseconds(10), .awake);
        view.f.player.drain();
        _ = view.f.drawing.?.due();
        if (!view.f.drawing.?.drawPixels(.{ .width = view.size[0], .height = view.size[1], .bytes = into })) return error.CannotDraw;
    }

    /// Where text is once there is some, or none, and it has stopped changing.
    fn text(view: *View, some: bool) !Box {
        var last: ?Box = null;
        var still: u8 = 0;
        const until = Fixture.now() + 15;
        while (Fixture.now() < until) {
            try view.draw(view.now);
            const box = view.changed();
            still = if (std.meta.eql(box, last)) still + 1 else 0;
            last = box;
            if (still >= 6 and (box != null) == some) return box orelse @splat(0);
        }
        return error.NeverHappened;
    }

    /// Left, top, right, bottom.
    fn changed(view: *const View) ?Box {
        var box: ?Box = null;
        const before = std.mem.bytesAsSlice([4]u8, view.plain);
        for (before, std.mem.bytesAsSlice([4]u8, view.now), 0..) |a, b, i| {
            const most = @max(@abs(@as(i32, a[0]) - b[0]), @abs(@as(i32, a[1]) - b[1]), @abs(@as(i32, a[2]) - b[2]));
            if (most < 40) continue;
            const x: i32 = @intCast(i % view.size[0]);
            const y: i32 = @intCast(i / view.size[0]);
            const old = box orelse Box{ x, y, x, y };
            box = .{ @min(old[0], x), @min(old[1], y), @max(old[2], x), @max(old[3], y) };
        }
        return box;
    }
};
