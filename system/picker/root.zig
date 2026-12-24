const std = @import("std");
const builtin = @import("builtin");
const core = @import("zeno-core");

const platform = switch (builtin.os.tag) {
    .linux => @import("linux/root.zig"),
    else => @import("dummy/root.zig"),
};

pub const Options = @import("Options.zig");

/// A file picker that is open. It waits on a thread of its own, so playback
/// goes on behind it.
pub const Request = struct {
    arena: std.heap.ArenaAllocator,
    options: Options,
    done: core.Callback,
    /// Empty when the picker was dismissed.
    paths: []const []const u8 = &.{},
    failed: ?Failure = null,

    pub const Failure = enum { no_library, no_answer };

    /// `done` is called once, on the picker's thread; the caller destroys the
    /// request after it. `gpa` must be safe to use from any thread.
    pub fn create(gpa: std.mem.Allocator, options: Options, done: core.Callback) !*Request {
        const r = try gpa.create(Request);
        errdefer gpa.destroy(r);
        r.* = .{ .arena = .init(gpa), .options = options, .done = done };

        const thread = try std.Thread.spawn(.{ .stack_size = 1 << 20 }, run, .{r});
        thread.detach();
        return r;
    }

    pub fn destroy(r: *Request) void {
        const gpa = r.arena.child_allocator;
        r.arena.deinit();
        gpa.destroy(r);
    }

    fn run(r: *Request) void {
        r.paths = platform.pick(r.arena.allocator(), r.options) catch |e| failed: {
            std.log.warn("file picker: {t}", .{e});
            r.failed = if (@as(anyerror, e) == error.NoDBusLibrary) .no_library else .no_answer;
            break :failed &.{};
        };
        r.done.run();
    }
};

test {
    std.testing.refAllDecls(platform);
}
