const std = @import("std");
const builtin = @import("builtin");
const core = @import("zeno-core");

const platform = switch (builtin.os.tag) {
    .linux => @import("linux/root.zig"),
    .windows => @import("windows/root.zig"),
    .macos => @import("macos/root.zig"),
    else => @import("dummy/root.zig"),
};

pub const Move = enum { sleep, shut_down };

pub const Order = union(enum) {
    /// Whether the computer would do it now.
    ask: Move,
    go: Move,
    /// The same by a command of the person's own.
    run: struct { move: Move, command: core.settings.Command },
    /// Shows it outside Zeno's window.
    warn: Words,

    pub const Words = struct { title: [:0]const u8, detail: [:0]const u8 };
};

pub const Answer = union(enum) {
    yes,
    /// By another program, whose name it is.
    held: Name,
    no,

    pub const Name = core.Text(48);
};

/// Carries out an order. It may take seconds, so never on the main thread.
/// Only the app itself is given `obey`: tests have one of their own.
pub const Obey = *const fn (io: std.Io, order: Order) Answer;
pub const obey: Obey = obeyAnywhere;

fn obeyAnywhere(io: std.Io, order: Order) Answer {
    return switch (order) {
        .run => |own| if (run(io, own.command.slice())) .yes else .no,
        else => platform.obey(io, order),
    };
}

fn run(io: std.Io, command: []const u8) bool {
    const shell = if (builtin.os.tag == .windows) [_][]const u8{ "cmd.exe", "/C" } else [_][]const u8{ "/bin/sh", "-c" };
    var child = std.process.spawn(io, .{ .argv = &(shell ++ .{command}), .stdin = .ignore, .stdout = .ignore }) catch return false;
    const term = child.wait(io) catch return false;
    return term == .exited and term.exited == 0;
}

/// An order on a thread of its own.
pub const Request = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    obey: Obey,
    order: Order,
    done: core.Callback,
    answer: Answer = .no,
    finished: std.atomic.Value(bool) = .init(false),

    /// `done` is called once, on the request's thread, when it has `finished`;
    /// the caller destroys the request after it. `gpa` must be safe to use
    /// from any thread.
    pub fn create(gpa: std.mem.Allocator, io: std.Io, how: Obey, order: Order, done: core.Callback) !*Request {
        const r = try gpa.create(Request);
        errdefer gpa.destroy(r);
        r.* = .{ .gpa = gpa, .io = io, .obey = how, .order = order, .done = done };
        const thread = try std.Thread.spawn(.{ .stack_size = 1 << 20 }, work, .{r});
        thread.detach();
        return r;
    }

    pub fn destroy(r: *Request) void {
        r.gpa.destroy(r);
    }

    fn work(r: *Request) void {
        // The request may be gone as soon as it is finished.
        const done = r.done;
        r.answer = r.obey(r.io, r.order);
        r.finished.store(true, .release);
        done.run();
    }
};

test "a command of one's own runs in a shell, and tells how it went" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [120]u8 = undefined;
    const own = try std.fmt.bufPrint(&buf, "cd .zig-cache/tmp/{s} && echo \"good night\" > said", .{tmp.sub_path});
    try std.testing.expectEqual(.yes, obey(io, .{ .run = .{ .move = .sleep, .command = .init(own) } }));
    var said: [16]u8 = undefined;
    try std.testing.expectEqualStrings("good night\n", try tmp.dir.readFile(io, "said", &said));
    try std.testing.expectEqual(.no, obey(io, .{ .run = .{ .move = .sleep, .command = .init("exit 3") } }));
}

test {
    if (builtin.os.tag == .linux) _ = @import("linux/tests.zig");
}
