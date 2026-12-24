pub const fonts = @import("fonts/root.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
