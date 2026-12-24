const std = @import("std");
const nanoui = @import("nanoui");

const ui = nanoui.ui;

pub const Transition = ui.motion.Transition;

/// Critically damped: settled in about a third of a second, with no bounce.
pub const panel: Transition = .{ .spring = .{ .stiffness = 400, .damping = 40 } };
/// The same for what takes the whole picture along: a little slower.
pub const slide: Transition = .{ .spring = .{ .stiffness = 256, .damping = 32 } };
pub const quick: Transition = .{ .tween = .{ .duration = 0.15, .ease = .ease_out } };

/// The value this frame of the moving thing `key`, a name unique in the
/// window, on its way to `target`. The first time it is asked for it is
/// `target`, so nothing moves when the window opens.
pub fn value(c: *ui.Context, key: []const u8, target: f32, transition: Transition) f32 {
    const got = c.motion_store.get(c.gpa, idOf(key), c.frame) orelse return target;
    const channel = &got.state.ch[0];
    if (got.fresh) channel.* = .at(target);
    channel.retarget(target, if (c.reduced_motion or c.reduce_motion) .instant else transition, 0, c.time);
    channel.sample(c.time);
    if (channel.moving) c.animationFrame();
    return @floatCast(channel.value);
}

/// How far the panel `key` is open, from 0 to 1; null once it is shut and
/// still. To be asked every frame, open or not, or a panel shut while unasked
/// would slide shut later.
pub fn reveal(c: *ui.Context, key: []const u8, open: bool) ?f32 {
    const p = std.math.clamp(value(c, key, if (open) 1 else 0, panel), 0, 1);
    if (!open and p < 0.002) return null;
    return p;
}

/// Seconds since `key` was last turned `on`, null while it is off. To be
/// asked every frame, on or off, or it would go on from where it was.
pub fn since(c: *ui.Context, key: []const u8, on: bool) ?f32 {
    const got = c.motion_store.get(c.gpa, idOf(key), c.frame) orelse return if (on) 0 else null;
    const began = &got.state.ch[0];
    const off = -1;
    if (got.fresh or !on) began.* = .at(off);
    if (!on) return null;
    if (began.value == off) began.* = .at(c.time);
    return @floatCast(c.time - began.value);
}

fn idOf(key: []const u8) u64 {
    return std.hash.Wyhash.hash(0x7a6d6f6e_6d6f7469, key);
}
