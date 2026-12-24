const std = @import("std");
const Folders = @import("../Folders.zig");

pub fn standard(io: std.Io, a: std.mem.Allocator) error{OutOfMemory}!?Folders {
    _ = .{ io, a };
    return null;
}
