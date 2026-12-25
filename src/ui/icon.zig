const std = @import("std");
const nanoui = @import("nanoui");

const ui = nanoui.ui;

pub const Name = enum {
    add,
    audio,
    back,
    bug,
    check,
    choose,
    close,
    documentation,
    film,
    forward,
    fullscreen,
    github,
    lock,
    muted,
    next,
    pause,
    picture,
    play,
    playlist,
    previous,
    remove,
    save,
    search,
    settings,
    shortcuts,
    subtitles,
    appearance,
    timer,
    volume,
    volume_low,
    warning,
    windowed,
    zeno,

    fn bytes(n: Name) []const u8 {
        return switch (n) {
            .volume_low => @embedFile("assets/icons/volume-low.svg"),
            inline else => |tag| @embedFile("assets/icons/" ++ @tagName(tag) ++ ".svg"),
        };
    }
};

/// The icon in a square about `size` points wide: a whole number of pixels,
/// so that it is sharp. A fraction of one more would also show, at its edge,
/// what lies next to it on the sheet nanoui keeps drawings on.
pub fn draw(c: *ui.Context, name: Name, size: f32, color: ui.Color) void {
    const side = @round(size * c.scale) / c.scale;
    const box = ui.div(c).size(side, side);
    defer box.end();
    ui.access.hide(c, box.index);
    _ = ui.svg(c, .{ .key = @tagName(name), .bytes = name.bytes(), .size = side, .color = color });
}

test "every icon is an SVG drawing" {
    for (std.enums.values(Name)) |n| try std.testing.expect(std.mem.startsWith(u8, n.bytes(), "<svg"));
}
