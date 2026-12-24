pub const clock = @import("clock.zig");
pub const env = @import("env.zig");
pub const fonts = @import("fonts/root.zig");

pub const Monitor = @import("Monitor.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
