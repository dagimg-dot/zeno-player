pub const builtin = @import("builtin.zig");

pub const Library = @import("theme.zig").Library;
pub const Rgba = @import("color.zig").Rgba;
pub const Theme = @import("theme.zig").Theme;
pub const Token = @import("theme.zig").Token;

test {
    _ = builtin;
    _ = @import("color.zig");
    _ = @import("theme.zig");
}
