const std = @import("std");
const builtin = @import("builtin");

const platform = switch (builtin.os.tag) {
    .linux => @import("linux/root.zig"),
    else => @import("dummy/root.zig"),
};

pub const Folders = @import("Folders.zig");

/// The folders this system keeps for an app, or null when it has none.
pub fn standard(io: std.Io, a: std.mem.Allocator) error{OutOfMemory}!?Folders {
    return platform.standard(io, a);
}

test {
    std.testing.refAllDecls(platform);
}
