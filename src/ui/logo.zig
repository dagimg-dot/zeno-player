const std = @import("std");
const nanoui = @import("nanoui");

const ui = nanoui.ui;
const pi = std.math.pi;

/// Zeno's mark: a shutter of three blades that opens on the play triangle.
/// The app icon is the same drawing, at rest, on the same grid of 64.
const grid = 64;
const rim = 26;
const wide = 16.5;
const gap = 2.6;
const scale = 0.96;
const tile_radius = 16;

/// The mark's own colours, whatever the theme: it is known by them.
const yellow: ui.Color = .hex(0xFFD60A);
const black: ui.Color = .hex(0x111111);

const opening_seconds = 1.2;
const turn_seconds = 1.9;

const outline_points = 27;

const Pose = struct {
    /// From the middle to a corner of the triangle.
    open: f32 = wide,
    /// In degrees.
    turned: f32 = 0,
    size: f32 = 1,
    opacity: f32 = 1,
};

/// The shutter turning open, `seconds` after it began, and then at rest.
pub fn opening(c: *ui.Context, side: f32, seconds: f32) void {
    if (still(c) or seconds >= opening_seconds) return draw(c, side, .{});
    c.animationFrame();
    const x = easeOut(part(seconds, 0.08, 1.15));
    draw(c, side, .{
        .open = wide * x,
        .turned = -120 * (1 - x),
        .size = std.math.lerp(0.88, 1, easeOut(part(seconds, 0, 0.6))),
        .opacity = part(seconds, 0, 0.22),
    });
}

/// The shutter turning for as long as something takes.
pub fn busy(c: *ui.Context, side: f32, seconds: f32) void {
    if (still(c)) return draw(c, side, .{});
    c.animationFrame();
    const x = easeInOut(part(@mod(seconds, turn_seconds), 0, 1.6));
    draw(c, side, .{ .open = wide * (1 - 0.45 * @sin(pi * x)), .turned = 120 * x });
}

pub fn atRest(c: *ui.Context, side: f32) void {
    draw(c, side, .{});
}

fn still(c: *const ui.Context) bool {
    return c.reduced_motion or c.reduce_motion;
}

fn draw(c: *ui.Context, side: f32, pose: Pose) void {
    const box = ui.div(c).size(side, side).rounded(side * tile_radius / grid).bg(yellow);
    defer box.end();
    ui.access.describe(c, box.index, .{ .role = .image, .label = "Zeno Player" });

    const canvas = ui.canvas(c, .{ .width = .{ .px = side }, .height = .{ .px = side } });
    for (0..3) |i| canvas.fill(&placed(i, side, pose), black.alpha(pose.opacity));
}

/// The outline of blade `i` on a tile `side` points wide.
fn placed(i: usize, side: f32, pose: Pose) [outline_points]ui.Point {
    const turned = pose.turned * pi / 180;
    const size = pose.size * scale * side / grid;
    const cos = @cos(turned) * size;
    const sin = @sin(turned) * size;
    const outline = Blade.of(@floatFromInt(i), pose.open).outline();
    var out: [outline_points]ui.Point = undefined;
    for (outline, &out) |p, *to| to.* = .{ .x = side / 2 + p.x * cos - p.y * sin, .y = side / 2 + p.x * sin + p.y * cos };
    return out;
}

/// One of the three, around a middle at 0, 0: from its tip to the rim, along
/// the rim, and back.
const Blade = struct {
    tip: ui.Point,
    out: ui.Point,
    back: ui.Point,

    fn of(i: f32, open: f32) Blade {
        const into = edge(i);
        const from = edge(i + 1);
        const p = corner(i, open);
        const q = corner(i + 1, open);
        const start: ui.Point = .{ .x = p.x - into.y * gap, .y = p.y + into.x * gap };
        // The blade begins where its own side meets the triangle's next edge.
        const along = cross(.{ .x = q.x - start.x, .y = q.y - start.y }, from) / cross(into, from);
        return .{
            .tip = .{ .x = start.x + into.x * along, .y = start.y + into.y * along },
            .out = toRim(q, from),
            .back = toRim(start, into),
        };
    }

    fn outline(b: Blade) [outline_points]ui.Point {
        var points: [outline_points]ui.Point = undefined;
        points[0] = b.tip;
        const from = std.math.atan2(b.out.y, b.out.x);
        const sweep = @mod(from - std.math.atan2(b.back.y, b.back.x), 2 * pi);
        const steps = points.len - 2;
        for (points[1..], 0..) |*p, i| {
            const angle = from - sweep * @as(f32, @floatFromInt(i)) / steps;
            p.* = .{ .x = rim * @cos(angle), .y = rim * @sin(angle) };
        }
        return points;
    }
};

fn corner(i: f32, open: f32) ui.Point {
    const angle = i * 2 * pi / 3;
    return .{ .x = open * @cos(angle), .y = open * @sin(angle) };
}

/// The way along the triangle's edge that ends in corner `i`.
fn edge(i: f32) ui.Point {
    const angle = i * 2 * pi / 3 + pi / 6.0;
    return .{ .x = @cos(angle), .y = @sin(angle) };
}

fn toRim(p: ui.Point, way: ui.Point) ui.Point {
    const b = p.x * way.x + p.y * way.y;
    const far = -b + @sqrt(b * b + rim * rim - p.x * p.x - p.y * p.y);
    return .{ .x = p.x + way.x * far, .y = p.y + way.y * far };
}

fn cross(a: ui.Point, b: ui.Point) f32 {
    return a.x * b.y - a.y * b.x;
}

fn part(t: f32, from: f32, to: f32) f32 {
    return std.math.clamp((t - from) / (to - from), 0, 1);
}

fn easeOut(x: f32) f32 {
    return 1 - std.math.pow(f32, 1 - x, 4);
}

fn easeInOut(x: f32) f32 {
    return if (x < 0.5) 8 * std.math.pow(f32, x, 4) else 1 - 8 * std.math.pow(f32, 1 - x, 4);
}

test "the mark at rest is the app icon's drawing" {
    const icon = @embedFile("assets/app/zeno-player.svg");
    const start = std.mem.indexOf(u8, icon, " d=\"").? + 4;
    const path = icon[start..std.mem.indexOfScalarPos(u8, icon, start, '"').?];
    var numbers = std.mem.tokenizeAny(u8, path, "MLAZ ");
    for (0..3) |i| {
        const blade: Blade = .of(@floatFromInt(i), wide);
        for ([_]ui.Point{ blade.tip, blade.out, blade.back }, 0..) |p, n| {
            // An arc's radii, slant and two flags come before where it ends.
            if (n == 2) for (0..5) |_| {
                _ = numbers.next();
            };
            for ([_]f32{ p.x, p.y }) |want| {
                try std.testing.expectApproxEqAbs(want, try std.fmt.parseFloat(f32, numbers.next().?), 0.002);
            }
        }
    }
    try std.testing.expectEqual(null, numbers.next());
}

test "the blades keep their shape and their middle however they are turned" {
    const side: f32 = 84;
    const middle = side / 2;
    const size = scale * side / grid;
    for ([_]f32{ 0, 4, 9, wide }) |open| for ([_]f32{ -120, -47, 0, 30, 90, 120 }) |turned| for (0..3) |i| {
        const drawn = placed(i, side, .{ .open = open, .turned = turned });
        const shape = Blade.of(@floatFromInt(i), open).outline();
        for (drawn, shape, 0..) |p, own, n| {
            try std.testing.expectApproxEqAbs(std.math.hypot(own.x, own.y) * size, std.math.hypot(p.x - middle, p.y - middle), 0.01);
            const next = (n + 1) % drawn.len;
            const wanted = std.math.hypot(shape[next].x - own.x, shape[next].y - own.y) * size;
            try std.testing.expectApproxEqAbs(wanted, std.math.hypot(drawn[next].x - p.x, drawn[next].y - p.y), 0.01);
        }
    };
}
