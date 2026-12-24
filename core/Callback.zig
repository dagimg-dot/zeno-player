const std = @import("std");

/// A function and what it acts on, in the form mpv and nanoui both take.
const Callback = @This();

ctx: ?*anyopaque,
call: *const fn (ctx: ?*anyopaque) callconv(.c) void,

pub fn of(target: anytype, comptime method: fn (@TypeOf(target)) void) Callback {
    const Target = @TypeOf(target);
    return .{ .ctx = @ptrCast(@constCast(target)), .call = struct {
        fn call(ctx: ?*anyopaque) callconv(.c) void {
            method(@as(Target, @ptrCast(@alignCast(ctx.?))));
        }
    }.call };
}

pub fn run(callback: Callback) void {
    callback.call(callback.ctx);
}

test "a callback acts on what it was made for" {
    const Counter = struct {
        n: u32 = 0,

        fn add(c: *@This()) void {
            c.n += 1;
        }
    };
    var counter: Counter = .{};
    const callback: Callback = .of(&counter, Counter.add);
    callback.run();
    callback.run();
    try std.testing.expectEqual(2, counter.n);
}
