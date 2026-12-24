const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");

/// One seek at a time, to the nearest keyframe, drawn by the CPU. For one thread.
const Decoder = @This();

pub const max_side = 400;

client: mpv.Client,
drawing: mpv.Drawing,
loaded: bool = false,
seeking: bool = false,
wanted: ?f64 = null,
size: ?[2]u32 = null,

/// `ready` is called on any thread when `poll` has something to read.
pub fn init(ready: core.Callback) !Decoder {
    const client: mpv.Client = try .initPreviews();
    errdefer client.deinit();
    const drawing: mpv.Drawing = try .software(client);

    drawing.listen(ready);
    client.listen(ready);
    return .{ .client = client, .drawing = drawing };
}

pub fn deinit(d: *Decoder) void {
    d.drawing.deinit();
    d.client.deinit();
}

pub fn open(d: *Decoder, path: [:0]const u8) void {
    d.* = .{ .client = d.client, .drawing = d.drawing };
    d.client.openAsIs(path);
}

/// One asked for before and not yet begun is skipped.
pub fn want(d: *Decoder, seconds: f64) void {
    d.wanted = seconds;
}

/// Begins the seek that is due. Answers with the width and height to `draw`
/// at when there is a new picture.
pub fn poll(d: *Decoder) ?[2]u32 {
    while (d.client.next()) |event| switch (event) {
        .loaded => d.loaded = true,
        .arrived => {
            d.seeking = false;
            d.size = fit(d.client.displaySize());
        },
        else => {},
    };

    if (d.loaded and !d.seeking) if (d.wanted) |seconds| {
        d.wanted = null;
        d.seeking = true;
        d.client.seekTo(seconds, .keyframe);
    };
    return if (d.drawing.due()) d.size else null;
}

pub fn draw(d: *Decoder, into: mpv.Drawing.Pixels) bool {
    return d.drawing.drawPixels(into);
}

/// The largest size of the video's shape within `max_side`, its width a
/// multiple of 16 so that rows are aligned as mpv's fast path wants.
fn fit(video: [2]i64) ?[2]u32 {
    if (video[0] <= 0 or video[1] <= 0) return null;
    const w: f64 = @floatFromInt(video[0]);
    const h: f64 = @floatFromInt(video[1]);
    const scale = @min(1, max_side / @max(w, h));
    const width = @max(16, @round(w * scale / 16) * 16);
    return .{ @intFromFloat(width), @intFromFloat(@max(2, @round(width * h / w))) };
}

test "a preview keeps the video's shape, within its size" {
    try std.testing.expectEqual([2]u32{ 400, 225 }, fit(.{ 3840, 2160 }));
    const tall = fit(.{ 1080, 1920 }).?;
    try std.testing.expectEqual(0, tall[0] % 16);
    try std.testing.expect(tall[1] <= 400 and tall[1] > tall[0]);
    try std.testing.expectEqual(null, fit(.{ 0, 0 }));
}
