const std = @import("std");
const core = @import("zeno-core");
const mpv = @import("zeno-mpv");

/// Single pictures out of files, each the nearest keyframe, drawn small by
/// the CPU. For one thread.
const Decoder = @This();

shape: Shape,
client: mpv.Client,
drawing: mpv.Drawing,
/// The one asked for, and the one mpv has got to: until they are the same
/// its news is of the last one.
file: mpv.Client.File = 0,
file_reached: mpv.Client.File = 0,
loaded: bool = false,
failed: bool = false,
seeking: bool = false,
wanted: ?f64 = null,
size: ?[2]u32 = null,

pub const Shape = union(enum) {
    /// The video's own, with the longest side in pixels.
    whole: f64,
    /// This width and height for all, cut to fill it. That is faster: mpv
    /// tells a video's size only after it waited for its picture to be drawn.
    filling: [2]u32,
};

/// `ready` is called on any thread when `poll` has something to read.
pub fn init(shape: Shape, ready: core.Callback) !Decoder {
    const client: mpv.Client = try .initPreviews(switch (shape) {
        .whole => .whole,
        .filling => .filling,
    });
    errdefer client.deinit();
    const drawing: mpv.Drawing = try .software(client);

    drawing.listen(ready);
    client.listen(ready);
    return .{ .shape = shape, .client = client, .drawing = drawing };
}

pub fn deinit(d: *Decoder) void {
    d.drawing.deinit();
    d.client.deinit();
}

/// The first picture is the one `percent` into the file.
pub fn open(d: *Decoder, path: [:0]const u8, percent: u8) void {
    d.* = .{ .shape = d.shape, .client = d.client, .drawing = d.drawing, .file = d.file + 1, .file_reached = d.file_reached };
    d.client.openStill(d.file, path, percent);
}

/// One asked for before and not yet begun is skipped.
pub fn want(d: *Decoder, seconds: f64) void {
    d.wanted = seconds;
}

/// Begins the seek that is due. Answers with the width and height to `draw`
/// at when there is a new picture.
pub fn poll(d: *Decoder) ?[2]u32 {
    while (d.client.next()) |event| switch (event) {
        .opening => |file| d.file_reached = file,
        .loaded => d.loaded = d.file_reached == d.file,
        .failed => d.failed = d.file_reached == d.file,
        .arrived => if (d.file_reached == d.file) {
            d.seeking = false;
            switch (d.shape) {
                .whole => |max_side| d.size = fit(d.client.displaySize(), max_side),
                .filling => {},
            }
        },
        else => {},
    };

    if (d.loaded and !d.seeking) if (d.wanted) |seconds| {
        d.wanted = null;
        d.seeking = true;
        d.client.seekTo(seconds, .keyframe);
    };
    const due = d.drawing.due();
    switch (d.shape) {
        .whole => return if (due) d.size else null,
        .filling => |size| {
            if (d.drawing.hasNew()) return if (d.loaded) size else null;
            // The last file's once more, which the next would wait for.
            if (due) d.drawing.skip();
            return null;
        },
    }
}

/// The caller's to free. Null when mpv has no picture to give after all.
pub fn draw(d: *Decoder, gpa: std.mem.Allocator, size: [2]u32) ?mpv.Drawing.Pixels {
    const bytes = gpa.alignedAlloc(u8, .@"64", @as(usize, size[0]) * size[1] * 4) catch return null;
    const pixels: mpv.Drawing.Pixels = .{ .width = size[0], .height = size[1], .bytes = bytes };
    if (d.drawing.drawPixels(pixels)) return pixels;
    gpa.free(bytes);
    return null;
}

/// The largest size of the video's shape within `max_side`, its width a
/// multiple of 16 so that rows are aligned as mpv's fast path wants.
fn fit(video: [2]i64, max_side: f64) ?[2]u32 {
    if (video[0] <= 0 or video[1] <= 0) return null;
    const w: f64 = @floatFromInt(video[0]);
    const h: f64 = @floatFromInt(video[1]);
    const scale = @min(1, max_side / @max(w, h));
    const width = @max(16, @round(w * scale / 16) * 16);
    return .{ @intFromFloat(width), @intFromFloat(@max(2, @round(width * h / w))) };
}

test "a preview keeps the video's shape, within its size" {
    try std.testing.expectEqual([2]u32{ 400, 225 }, fit(.{ 3840, 2160 }, 400));
    const tall = fit(.{ 1080, 1920 }, 400).?;
    try std.testing.expectEqual(0, tall[0] % 16);
    try std.testing.expect(tall[1] <= 400 and tall[1] > tall[0]);
    try std.testing.expectEqual(null, fit(.{ 0, 0 }, 400));
}
