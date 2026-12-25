const std = @import("std");
const builtin = @import("builtin");

const platform = switch (builtin.os.tag) {
    .linux => @import("linux/root.zig"),
    else => @import("dummy/root.zig"),
};

/// Whether `Catalog` knows this system's fonts. Where it doesn't, the
/// interface library finds them by itself.
pub const available = platform.available;

/// Every font installed, by its family and by the characters it holds. Reading
/// it takes some tens of milliseconds.
pub const Catalog = platform.Catalog;

pub const Font = @import("Font.zig");

test {
    std.testing.refAllDecls(platform);
}
