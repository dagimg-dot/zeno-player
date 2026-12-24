const std = @import("std");
const core = @import("zeno-core");
const option = @import("../option.zig");

pub const Buffers = [5]option.Buffer;

const Edge = struct {
    border: [:0]const u8,
    outline: f32,
    shadow: f32,
    back: [:0]const u8,

    fn of(style: core.SubtitleStyle) Edge {
        return switch (style.edge) {
            .outline => .{ .border = "outline-and-shadow", .outline = 1.65, .shadow = 0, .back = "#00000000" },
            .shadow => .{ .border = "outline-and-shadow", .outline = 0.5, .shadow = 1.8, .back = "#D0000000" },
            // The box's padding is the shadow's offset.
            .box => .{ .border = "background-box", .outline = 0, .shadow = 4, .back = "#B8000000" },
        };
    }
};

fn fontName(font: core.SubtitleStyle.Font) [:0]const u8 {
    return switch (font) {
        .sans => "sans-serif",
        .serif => "serif",
        .mono => "monospace",
    };
}

/// All but the position, which also depends on what covers the picture.
pub fn options(style: core.SubtitleStyle, buf: *Buffers) [9]option.Option {
    const edge: Edge = .of(style);
    return .{
        .{ "sub-scale", option.value(&buf[0], "{d}.{d:0>2}", .{ style.size / 100, style.size % 100 }) },
        .{ "sub-color", option.value(&buf[1], "{f}", .{style.color}) },
        .{ "sub-font", fontName(style.font) },
        .{ "sub-bold", if (style.bold) "yes" else "no" },
        .{ "sub-border-style", edge.border },
        .{ "sub-outline-size", option.value(&buf[2], "{d}", .{edge.outline}) },
        .{ "sub-shadow-offset", option.value(&buf[3], "{d}", .{edge.shadow}) },
        .{ "sub-back-color", edge.back },
        .{ "sub-ass-override", if (style.restyle) "force" else "scale" },
    };
}

/// How many the picture's height is divided into for `sampleOptions`.
pub const lines = "720";

/// The same look for text that isn't a subtitle, `percent` down the picture.
/// mpv scales and places that by other rules: these numbers were measured
/// against real subtitles, in windows of many shapes.
pub fn sampleOptions(style: core.SubtitleStyle, percent: u8, buf: *Buffers) [11]option.Option {
    const edge: Edge = .of(style);
    const scale = @as(f32, @floatFromInt(style.size)) / 100;
    const down = (720 - 32.5 * scale) * @as(f32, @floatFromInt(percent)) / 100;
    // It stays whole at the very top.
    const bottom = 720 - @max(down, 38 * scale);

    return .{
        .{ "osd-font-size", option.value(&buf[0], "{d:.2}", .{38 * scale}) },
        .{ "osd-color", option.value(&buf[1], "{f}", .{style.color}) },
        .{ "osd-font", fontName(style.font) },
        .{ "osd-bold", if (style.bold) "yes" else "no" },
        .{ "osd-border-style", edge.border },
        .{ "osd-outline-size", option.value(&buf[2], "{d:.3}", .{edge.outline * scale}) },
        .{ "osd-shadow-offset", option.value(&buf[3], "{d:.3}", .{edge.shadow * scale}) },
        .{ "osd-back-color", edge.back },
        .{ "osd-align-x", "center" },
        .{ "osd-align-y", "bottom" },
        .{ "osd-margin-y", option.value(&buf[4], "{d:.0}", .{bottom}) },
    };
}

test "the size is written as mpv's factor" {
    var buf: Buffers = undefined;
    try std.testing.expectEqualStrings("1.05", options(.{ .size = 105 }, &buf)[0][1]);
    try std.testing.expectEqualStrings("0.50", options(.{ .size = 50 }, &buf)[0][1]);
}
