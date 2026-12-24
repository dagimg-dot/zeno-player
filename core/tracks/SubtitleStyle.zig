const std = @import("std");

const SubtitleStyle = @This();

pub const Font = enum { sans, serif, mono };

pub const Edge = enum { outline, shadow, box };

pub const Color = struct {
    r: u8,
    g: u8,
    b: u8,

    pub fn parse(text: []const u8) ?Color {
        if (text.len != 7 or text[0] != '#') return null;
        for (text[1..]) |ch| if (!std.ascii.isHex(ch)) return null;
        const v = std.fmt.parseInt(u24, text[1..], 16) catch return null;
        return .{ .r = @intCast(v >> 16), .g = @intCast(v >> 8 & 0xff), .b = @intCast(v & 0xff) };
    }

    pub fn format(color: Color, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("#{X:0>2}{X:0>2}{X:0>2}", .{ color.r, color.g, color.b });
    }
};

pub const palette = [_]struct { name: []const u8, color: Color }{
    .{ .name = "White", .color = .{ .r = 0xff, .g = 0xff, .b = 0xff } },
    .{ .name = "Grey", .color = .{ .r = 0xc4, .g = 0xc4, .b = 0xc4 } },
    .{ .name = "Yellow", .color = .{ .r = 0xff, .g = 0xe1, .b = 0x4d } },
    .{ .name = "Orange", .color = .{ .r = 0xff, .g = 0xb0, .b = 0x57 } },
    .{ .name = "Green", .color = .{ .r = 0x8c, .g = 0xe9, .b = 0x9a } },
    .{ .name = "Cyan", .color = .{ .r = 0x7d, .g = 0xe3, .b = 0xf4 } },
    .{ .name = "Pink", .color = .{ .r = 0xff, .g = 0xa8, .b = 0xc9 } },
};

pub const min_size = 50;
pub const max_size = 250;

/// Percent of the usual size.
size: u8 = 100,
/// How far down the picture they sit: 0 at its top, 100 at its bottom.
position: u8 = 100,
color: Color = palette[0].color,
font: Font = .sans,
bold: bool = false,
edge: Edge = .outline,
/// Also for subtitles that come with a look of their own (ASS).
restyle: bool = false,

pub const default: SubtitleStyle = .{};

test "a colour round-trips through its text" {
    var buf: [8]u8 = undefined;
    for (palette) |p| {
        const text = try std.fmt.bufPrint(&buf, "{f}", .{p.color});
        try std.testing.expectEqual(p.color, Color.parse(text).?);
    }
    for ([_][]const u8{ "", "#fff", "#12345g", "1234567", "#+12345", "#1_2_34" }) |bad| try std.testing.expectEqual(null, Color.parse(bad));
}
