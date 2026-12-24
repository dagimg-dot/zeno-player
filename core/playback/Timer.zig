const std = @import("std");

/// Ends playback at a moment chosen ahead: after a while, or once the file or
/// the playlist is over. Every `now` is in seconds, on a clock that goes on
/// while the computer sleeps.
const Timer = @This();

pub const When = enum { time, file, playlist };
pub const Action = enum { pause, quit, sleep, shut_down };

/// What a person sets.
pub const Plan = struct {
    when: When = .time,
    minutes: u8 = 30,
    action: Action = .pause,
};

pub const least_minutes = 5;
pub const most_minutes = 180;
pub const more_minutes = 10;

/// Seconds before its time in which it warns and the sound fades.
pub const last_call = 60;
/// How quiet the sound gets in them, in decibels.
const quietest = -40;
/// Seconds between two looks that only a computer that slept can explain.
const nap = 30;

plan: Plan,
/// Null while the file or the playlist it waits for goes on.
due: ?f64,
looked: f64,

pub fn start(plan: Plan, now: f64) Timer {
    return .{
        .plan = plan,
        .due = if (plan.when == .time) now + minutes(plan.minutes) else null,
        .looked = now,
    };
}

fn minutes(n: u8) f64 {
    return @as(f64, @floatFromInt(n)) * std.time.s_per_min;
}

pub const News = enum {
    none,
    /// What `format` says is no longer the same.
    changed,
    last_call,
    up,
    /// The computer slept in the meantime. Whoever wakes it is up, and
    /// wouldn't thank a timer from last night.
    slept,
};

/// To be called every second.
pub fn look(t: *Timer, now: f64, playing: bool) News {
    const before = t.looked;
    t.looked = now;
    if (now - before > nap) return .slept;

    const due = t.due orelse return .none;
    // Someone went on after the end it had waited for.
    if (playing and t.plan.when != .time) {
        t.due = null;
        return .changed;
    }
    if (now >= due) return .up;
    if (due - now <= last_call) return .last_call;
    return if (wholeMinutes(due - now) != wholeMinutes(due - before)) .changed else .none;
}

/// The file is over, and with it the playlist when it was the `last`. True
/// when that is what the timer waited for: nothing more is to play.
pub fn ended(t: *Timer, last: bool) bool {
    switch (t.plan.when) {
        .time => return false,
        .file => {},
        .playlist => if (!last) return false,
    }
    t.due = if (t.plan.action == .pause) t.looked else t.looked + last_call;
    return true;
}

pub fn extend(t: *Timer) void {
    if (t.due) |*due| due.* += minutes(more_minutes);
}

pub fn isLastCall(t: *const Timer) bool {
    return if (t.due) |due| due - t.looked <= last_call else false;
}

/// How much louder than usual the sound is to be, in decibels.
pub fn gain(t: *const Timer) f64 {
    const left = (t.due orelse return 0) - t.looked;
    return if (left < last_call) quietest * (1 - @max(0, left) / last_call) else 0;
}

fn wholeMinutes(seconds: f64) u32 {
    return @intFromFloat(@ceil(@max(0, seconds) / std.time.s_per_min));
}

/// The time left, as "29 min", and in the last minute "42 s". Nothing while
/// it waits for an end.
pub fn writeLeft(t: *const Timer, w: *std.Io.Writer) std.Io.Writer.Error!void {
    const left = @max(0, (t.due orelse return) - t.looked);
    if (left > last_call) try w.print("{d} min", .{wholeMinutes(left)}) else try w.print("{d} s", .{@as(u32, @intFromFloat(@ceil(left)))});
}

/// What is going to happen, as "Pausing in 29 min".
pub fn format(t: Timer, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.writeAll(switch (t.plan.action) {
        .pause => "Pausing",
        .quit => "Closing Zeno",
        .sleep => "The computer sleeps",
        .shut_down => "The computer shuts down",
    });
    if (t.due == null) return w.writeAll(switch (t.plan.when) {
        .time, .file => " when this file ends",
        .playlist => " when the playlist ends",
    });
    try w.writeAll(" in ");
    try t.writeLeft(w);
}

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn expectSays(want: []const u8, t: Timer) !void {
    var buf: [80]u8 = undefined;
    try std.testing.expectEqualStrings(want, try std.fmt.bufPrint(&buf, "{f}", .{t}));
}

test "a timer counts down in minutes, then in seconds, and is up once" {
    var t: Timer = .start(.{ .minutes = 5, .action = .shut_down }, 1000);
    try expectSays("The computer shuts down in 5 min", t);
    try expectEqual(.none, t.look(1001, true));
    try expectEqual(.none, t.look(1002, true));
    var now: f64 = 1002;
    var changes: u8 = 0;
    while (now < 1240) : (now += 1) switch (t.look(now, true)) {
        .none => {},
        .changed => changes += 1,
        else => return error.TooSoon,
    };
    try expectEqual(3, changes);
    try expectSays("The computer shuts down in 2 min", t);
    try expect(!t.isLastCall() and t.gain() == 0);

    try expectEqual(.last_call, t.look(1240, true));
    try expectSays("The computer shuts down in 60 s", t);
    try expect(t.isLastCall());
    try expectEqual(.last_call, t.look(1269.5, true));
    try expectSays("The computer shuts down in 31 s", t);
    try expectEqual(.last_call, t.look(1299, true));
    try expectEqual(.up, t.look(1300, true));
}

test "the sound fades evenly in the last minute, and comes back with more time" {
    var t: Timer = .start(.{ .minutes = 5 }, 0);
    t.looked = 270;
    try expectEqual(-20, t.gain());
    t.looked = 300;
    try expectEqual(-40, t.gain());
    t.extend();
    try expectEqual(0, t.gain());
    try expectSays("Pausing in 10 min", t);
}

test "a timer for the end of the file lets nothing play after it" {
    var t: Timer = .start(.{ .when = .file, .action = .sleep }, 0);
    try expectSays("The computer sleeps when this file ends", t);
    try expectEqual(.none, t.look(1, true));
    try expect(t.ended(false));
    try expectSays("The computer sleeps in 60 s", t);
    try expectEqual(.last_call, t.look(3, false));

    // Someone plays on, and the timer waits for that to end.
    try expectEqual(.changed, t.look(4, true));
    try expectSays("The computer sleeps when this file ends", t);
}

test "a timer for the end of the playlist lets it play to its end" {
    var t: Timer = .start(.{ .when = .playlist, .action = .pause }, 0);
    try expectSays("Pausing when the playlist ends", t);
    try expect(!t.ended(false));
    try expect(t.ended(true));
    try expectEqual(.up, t.look(1, false));

    var minutes_only: Timer = .start(.{}, 0);
    try expect(!minutes_only.ended(true));
}

test "a timer from before the computer slept does nothing when it wakes" {
    var t: Timer = .start(.{ .minutes = 30, .action = .shut_down }, 0);
    try expect(t.look(1, false) != .up);
    try expectEqual(.slept, t.look(8 * std.time.s_per_hour, false));
    // One that waits for a film to end as well.
    var waiting: Timer = .start(.{ .when = .file, .action = .shut_down }, 0);
    try expectEqual(.slept, waiting.look(8 * std.time.s_per_hour, true));
}
