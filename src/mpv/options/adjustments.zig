const std = @import("std");
const core = @import("zeno-core");
const option = @import("../option.zig");

pub const Buffers = [4]option.Buffer;

pub fn options(a: core.Adjustments, buf: *Buffers) [7]option.Option {
    return .{
        .{ "video-aspect-override", switch (a.shape) {
            .own => "-2",
            .wide => "16:9",
            .classic => "4:3",
            .cinema => "2.39",
        } },
        .{ "video-rotate", switch (a.turn) {
            .none => "0",
            .right => "90",
            .half => "180",
            .left => "270",
        } },
        .{ "panscan", if (a.fill) "1" else "0" },
        // mpv counts doublings.
        .{ "video-zoom", option.value(&buf[0], "{d:.4}", .{@log2(@as(f64, @floatFromInt(a.zoom)) / 100)}) },
        .{ "brightness", option.value(&buf[1], "{d}", .{a.brightness}) },
        .{ "contrast", option.value(&buf[2], "{d}", .{a.contrast}) },
        .{ "saturation", option.value(&buf[3], "{d}", .{a.saturation}) },
    };
}

test "zoom is written in doublings, and light keeps its sign" {
    var buf: Buffers = undefined;
    const got = options(.{ .zoom = 200, .brightness = -15 }, &buf);
    try std.testing.expectEqualStrings("1.0000", got[3][1]);
    try std.testing.expectEqualStrings("-15", got[4][1]);
    try std.testing.expectEqualStrings("0.0000", options(.default, &buf)[3][1]);
}
