const std = @import("std");
const nanoui = @import("nanoui");
const scale = @import("scale.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

/// Across, and while the pointer or the keyboard is on it.
const knob: f32 = 10;
const lively_knob: f32 = 13;

pub const Slider = struct {
    interaction: ui.Interaction,
    /// Where along the track the pointer is, 0 to 1; null before the first layout.
    pointer: ?f32,
};

fn line(c: *ui.Context, x: f32, w: f32, box_height: f32, h: f32, color: ui.Color) void {
    const d = ui.div(c).absolute().offset(x, (box_height - h) / 2).size(@max(0, w), h).bg(color);
    d.end();
}

/// Each place 0 to 1.
pub const Options = struct {
    /// Where the track is filled from.
    origin: f32 = 0,
    /// Tab stops on it, and the track leaves room for the ring that shows it.
    focusable: bool = false,
    ticks: []const f32 = &.{},
    /// A stretch, or only its start.
    span: ?struct { from: f32, to: ?f32 } = null,
};

/// Draws the track in a box `width` wide and `height` tall, filled to `value`.
pub fn draw(c: *ui.Context, k: theme.Colors, width: ui.Length, height: f32, value: f32, opts: Options, desc: ui.access.Describe) Slider {
    const inset: f32 = if (opts.focusable) 7 else 0;
    const box = ui.div(c).row().h(height).px(inset).itemsCenter().rounded(scale.round.control).control();
    defer box.end();
    c.node(box.index).style.width = width;
    const it = c.interact(box.index, .{ .focusable = opts.focusable });
    ui.access.describe(c, box.index, desc);
    const lively = it.hovered or it.pressed or it.focused;
    const thickness: f32 = if (lively) 6 else 4;
    const w = if (it.rect) |r| r.w - 2 * inset else 0;
    // How wide it is shows only in the next frame, which nothing else may ask for.
    if (it.rect == null) c.animationFrame();
    const filled = w * std.math.clamp(value, 0, 1);
    if (opts.span) |span| if (span.to) |to| {
        // Wider than the track, or an accent like the text would hide it.
        line(c, w * span.from, w * (to - span.from), height, 12, k.text.alpha(0.3));
    };
    {
        const track = ui.div(c).row().wFull().h(thickness).roundedFull().bg(k.border).clip();
        defer track.end();
        const from = w * opts.origin;
        const fill = ui.div(c).absolute().offset(@min(from, filled), 0).size(@abs(filled - from), thickness).bg(k.accent);
        fill.end();
    }
    for (opts.ticks) |at| line(c, w * at, 2, height, thickness, k.panel);
    if (opts.span) |span| {
        line(c, w * span.from, 3, height, 14, k.text);
        if (span.to) |to| line(c, w * to, 3, height, 14, k.text);
    }
    const across = if (lively) lively_knob else knob;
    const x = std.math.clamp(filled - across / 2, 0, @max(0, w - across));
    const dot = ui.div(c).absolute().offset(x, (height - across) / 2).size(across, across).roundedFull().bg(k.accent).shadowSm();
    dot.end();
    return .{
        .interaction = it,
        .pointer = if (w > 0) std.math.clamp((c.input.mouse.x - it.rect.?.x - inset) / w, 0, 1) else null,
    };
}

test "the knob is where the track is filled to, with and without room for a ring" {
    const Case = struct {
        opts: Options,

        fn view(case: *@This(), c: *ui.Context) void {
            _ = draw(c, std.mem.zeroes(theme.Colors), .{ .px = 200 }, 24, 0.5, case.opts, .{});
        }
    };
    for ([_]Options{ .{}, .{ .focusable = true } }) |opts| {
        var case: Case = .{ .opts = opts };
        var t: ui.Tester = undefined;
        try t.init(std.testing.allocator, .init(&case, Case.view), .{ .width = 200, .height = 24 });
        defer t.deinit();
        for ([_]f32{ knob, lively_knob }) |across| {
            for (0..3) |_| t.frame();
            const dot = for (t.ctx.nodes.items) |n| {
                if (n.rect.w == across) break n.rect;
            } else return error.NoKnob;
            try std.testing.expectApproxEqAbs(100, dot.x + dot.w / 2, 0.51);
            t.moveTo(100, 12);
        }
    }
}
