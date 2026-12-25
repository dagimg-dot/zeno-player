const std = @import("std");

/// Two fingers sliding on a touchpad. The way they set out settles what they
/// change, and they keep to it until they lift.
const Swipe = @This();

pub const What = enum { volume, seek, nothing };
/// What the pointer is on. Over the video sideways seeks, and up and down is
/// the volume; on a slider both ways move it.
pub const Over = enum { video, seek_bar, volume };

/// Points gone before anything changes: fingers at rest are never quite still.
const slack = 8;
/// Points a second. Below the first the fingers are placing something, from
/// the second on they are throwing it.
const careful = 150;
const swift = 1500;
/// Seconds of the file for a point, while careful.
const careful_seconds = 0.03;
/// Points for the whole of the file, once swift, when not on the seek bar.
const whole_file = 15_000;
/// Points for one percent of the volume.
const percent = 7;

over: Over = .video,
/// Null until it is settled.
what: ?What = null,
sideways: bool = false,
right: f32 = 0,
up: f32 = 0,
/// Points a second, evened out: some frames have more of the touchpad's
/// events than others.
speed: f32 = 0,
moved_at: f64 = 0,
/// Where what they change was, and where they have it: percent, or seconds.
from: f64 = 0,
at: f64 = 0,

/// The fingers went `right` and `up`, in points, by `now`. How far that is
/// along the way they set out: to the right or up is more.
pub fn slide(s: *Swipe, right: f32, up: f32, now: f64) f32 {
    if (right == 0 and up == 0) return 0;
    const since: f32 = @floatCast(std.math.clamp(now - s.moved_at, 0.004, 0.1));
    s.speed += (@max(@abs(right), @abs(up)) / since - s.speed) * 0.4;
    s.moved_at = now;
    if (s.what != null) return if (s.sideways) right else up;

    s.right += right;
    s.up += up;
    if (@max(@abs(s.right), @abs(s.up)) < slack) return 0;
    s.sideways = @abs(s.right) > @abs(s.up);
    s.what = switch (s.over) {
        .video => if (s.sideways) .seek else .volume,
        .seek_bar => .seek,
        .volume => .volume,
    };
    return 0;
}

pub fn volume(points: f32) f64 {
    return points / percent;
}

/// Seconds to go for `points`, in a file of `length` seconds whose seek bar is
/// `bar` points wide. Careful fingers find a moment in a film of any length,
/// and swift ones cross it.
pub fn seconds(s: *const Swipe, points: f32, length: f64, bar: f32) f64 {
    const reach: f64 = if (s.over == .seek_bar) @max(1, bar) else whole_file;
    const most = @max(careful_seconds, length / reach);
    const haste = std.math.clamp((s.speed - careful) / (swift - careful), 0, 1);
    return points * std.math.lerp(careful_seconds, most, @as(f64, haste));
}

const frame = 1.0 / 60.0;

/// Slides steadily, and says how far it got.
fn run(s: *Swipe, right: f32, up: f32, frames: usize) f32 {
    var far: f32 = 0;
    for (0..frames) |_| far += s.slide(right, up, s.moved_at + frame);
    return far;
}

test "the way the fingers set out is what they change until they lift" {
    var s: Swipe = .{};
    _ = run(&s, 3, 1, 5);
    try std.testing.expectEqual(.seek, s.what.?);
    // Up now, which was not where they set out for.
    try std.testing.expectEqual(0, run(&s, 0, 20, 5));
    try std.testing.expectEqual(.seek, s.what.?);

    s = .{};
    _ = run(&s, -1, -3, 5);
    try std.testing.expectEqual(.volume, s.what.?);
    try std.testing.expectEqual(-30, run(&s, 9, -3, 10));
}

test "on a slider both ways move it, up and to the right for more" {
    for ([_]Over{ .seek_bar, .volume }, [_]What{ .seek, .volume }) |over, what| {
        for ([_][2]f32{ .{ 5, 0 }, .{ 0, 5 } }) |way| {
            var s: Swipe = .{ .over = over };
            _ = run(&s, way[0], way[1], 4);
            try std.testing.expectEqual(what, s.what.?);
            try std.testing.expectEqual(50, run(&s, way[0], way[1], 10));
        }
    }
}

test "fingers that only rest change nothing" {
    var s: Swipe = .{};
    for (0..200) |i| _ = s.slide(if (i % 2 == 0) 1.5 else -1.5, if (i % 3 == 0) 1 else -0.5, s.moved_at + frame);
    try std.testing.expectEqual(null, s.what);
}

test "careful fingers find a moment, swift ones cross the film" {
    const film = 2 * 3600;
    var slow: Swipe = .{};
    try std.testing.expectApproxEqAbs(3, slow.seconds(run(&slow, 1.5, 0, 72), film, 800), 0.3);
    slow.over = .seek_bar;
    try std.testing.expectApproxEqAbs(3, slow.seconds(100, film, 800), 0.3);

    var fast: Swipe = .{};
    _ = run(&fast, 30, 0, 20);
    try std.testing.expectApproxEqAbs(48, fast.seconds(100, film, 800), 1);
    // The bar's knob goes as far as the fingers do.
    fast.over = .seek_bar;
    try std.testing.expectApproxEqAbs(film, fast.seconds(800, film, 800), 1);
    // A short clip is not over before it began.
    fast.over = .video;
    try std.testing.expectApproxEqAbs(3, fast.seconds(100, 60, 800), 0.01);
}
