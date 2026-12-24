const std = @import("std");
const core = @import("zeno-core");
const option = @import("../option.zig");

pub const Buffers = [2]option.Buffer;

const Edge = struct { border: [:0]const u8, outline: [:0]const u8, shadow: [:0]const u8, back: [:0]const u8 };

/// All but the position, which also depends on what covers the picture.
pub fn options(style: core.SubtitleStyle, buf: *Buffers) [9]option.Option {
    const edge: Edge = switch (style.edge) {
        .outline => .{ .border = "outline-and-shadow", .outline = "1.65", .shadow = "0", .back = "#00000000" },
        .shadow => .{ .border = "outline-and-shadow", .outline = "0.5", .shadow = "1.8", .back = "#D0000000" },
        // The box's padding is the shadow's offset.
        .box => .{ .border = "background-box", .outline = "0", .shadow = "4", .back = "#B8000000" },
    };

    return .{
        .{ "sub-scale", option.value(&buf[0], "{d}.{d:0>2}", .{ style.size / 100, style.size % 100 }) },
        .{ "sub-color", option.value(&buf[1], "{f}", .{style.color}) },
        .{ "sub-font", switch (style.font) {
            .sans => "sans-serif",
            .serif => "serif",
            .mono => "monospace",
        } },
        .{ "sub-bold", if (style.bold) "yes" else "no" },
        .{ "sub-border-style", edge.border },
        .{ "sub-outline-size", edge.outline },
        .{ "sub-shadow-offset", edge.shadow },
        .{ "sub-back-color", edge.back },
        .{ "sub-ass-override", if (style.restyle) "force" else "scale" },
    };
}

test "the size is written as mpv's factor" {
    var buf: Buffers = undefined;
    try std.testing.expectEqualStrings("1.05", options(.{ .size = 105 }, &buf)[0][1]);
    try std.testing.expectEqualStrings("0.50", options(.{ .size = 50 }, &buf)[0][1]);
}
