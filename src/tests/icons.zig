const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;
const icon = @import("zeno-ui").icon;

const names = [_]icon.Name{ .subtitles, .settings, .playlist, .fullscreen };

/// Icons in black surroundings, and pictures that come and go beside them.
const Scene = struct {
    size: f32,
    picture: u32 = 0,
    pixels: []const u8,

    fn view(s: *Scene, c: *ui.Context) void {
        for (names, 0..) |n, i| {
            ui.key(c, @tagName(n));
            const b = ui.div(c).fixed().offset(place(i), 20).size(30, 30);
            defer b.end();
            icon.draw(c, n, s.size, ui.Color.white);
        }
        if (s.picture == 0) return;
        const b = ui.div(c).fixed().offset(20, 80);
        defer b.end();
        _ = ui.image(c, .{ .key = c.print("p-{d}", .{s.picture}), .source = .{ .pixels = .{ .width = 400, .height = 224, .bgra = s.pixels, .stride = 1600 } }, .box = .{ .w = 216, .h = 121 } });
    }

    fn place(i: usize) f32 {
        return 20 + 40 * @as(f32, @floatFromInt(i));
    }
};

test "an icon has nothing round it, whatever pictures were shown before" {
    const white = try std.testing.allocator.alloc(u8, 1600 * 224);
    defer std.testing.allocator.free(white);
    @memset(white, 255);
    for ([_]f32{ 15, 19, 21 }) |size| {
        var s: Scene = .{ .size = size, .pixels = white };
        var black: ui.Theme = .dark_theme;
        black.background = ui.Color.black;
        var t: ui.Tester = undefined;
        try t.init(std.testing.allocator, .init(&s, Scene.view), .{ .width = 260, .height = 220, .scale = 1.5, .theme = black });
        defer t.deinit();
        // Enough of them to use the sheet nanoui keeps pictures on over again.
        for (1..160) |n| {
            s.picture = @intCast(n);
            t.frame();
        }
        const px = try t.render(std.testing.allocator);
        defer std.testing.allocator.free(px.bytes);
        // The drawings keep 2 of their 24 units clear on every side.
        for (0..names.len) |i| {
            const x0: usize = @intFromFloat(@round(Scene.place(i) * 1.5));
            const y0: usize = 30;
            const side: usize = @intFromFloat(@ceil(size * 1.5));
            for (0..side + 2) |along| for ([_]usize{ side - 1, side }) |edge| {
                try std.testing.expectEqual(0, px.bytes[((y0 + along) * px.width + x0 + edge) * 4]);
                try std.testing.expectEqual(0, px.bytes[((y0 + edge) * px.width + x0 + along) * 4]);
            };
        }
    }
}
