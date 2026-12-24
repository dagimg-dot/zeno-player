const std = @import("std");
const Options = @import("../Options.zig");

pub fn pick(a: std.mem.Allocator, options: Options) error{Unsupported}![]const []const u8 {
    _ = .{ a, options };
    return error.Unsupported;
}
