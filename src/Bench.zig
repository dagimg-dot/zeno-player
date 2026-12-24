const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const State = @import("zeno-app").State;

/// Prints what a stretch of playback showed, after a moment to start up, and
/// quits.
const Bench = @This();

const settle_ms = 2000;

const Counts = struct {
    time: f64 = 0,
    cpu: f64 = 0,
    ui_frames: u64 = 0,
    dropped: i64 = 0,
    decoder_dropped: i64 = 0,
    delayed: i64 = 0,
};

app: *nanoui.App,
io: std.Io,
state: *State,
before: Counts = .{},

/// `b` must stay where it is until the app quits.
pub fn start(b: *Bench, seconds: u32) void {
    const first: core.Callback = .of(b, begin);
    const last: core.Callback = .of(b, finish);
    nanoui.App.after(settle_ms, first.ctx, first.call);
    nanoui.App.after(settle_ms + @as(u64, seconds) * std.time.ms_per_s, last.ctx, last.call);
}

fn begin(b: *Bench) void {
    b.before = b.count();
    b.state.screen.measure();
}

fn count(b: *Bench) Counts {
    const client = b.state.player.client;
    return .{
        .time = system.clock.now(b.io),
        .cpu = system.clock.cpu(b.io),
        .ui_frames = b.state.frames,
        .dropped = client.int("frame-drop-count"),
        .decoder_dropped = client.int("decoder-frame-drop-count"),
        .delayed = client.int("vo-delayed-frame-count"),
    };
}

fn finish(b: *Bench) void {
    const client = b.state.player.client;
    const was = b.before;
    const now = b.count();
    const seconds = now.time - was.time;
    const video = b.state.screen.stats();

    var format: [32]u8 = undefined;
    var fps: [32]u8 = undefined;
    var hwdec: [32]u8 = undefined;
    std.debug.print("video {d}x{d} {s} at {s} fps, hwdec {s}; surface {d}x{d}\n", .{
        client.int("width"),                client.int("height"),                 client.text("video-format", &format),
        client.text("container-fps", &fps), client.text("hwdec-current", &hwdec), video.width,
        video.height,
    });
    std.debug.print("{d:.1} s: drawn {d} ({d:.1}/s), on screen {d}, replaced unseen {d}, zero-copy {d}\n", .{
        seconds, video.drawn, @as(f64, @floatFromInt(video.drawn)) / seconds, video.shown, video.discarded, video.zero_copy,
    });
    std.debug.print("dropped: output {d}, decoder {d}; delayed {d}; waited for a buffer {d}; longest gap {d:.1} ms\n", .{
        now.dropped - was.dropped, now.decoder_dropped - was.decoder_dropped, now.delayed - was.delayed,
        video.starved,             video.longest_gap * std.time.ms_per_s,
    });
    std.debug.print("UI frames {d}; CPU {d:.0}% of one core\n", .{ now.ui_frames - was.ui_frames, (now.cpu - was.cpu) / seconds * 100 });
    b.app.quit();
}
