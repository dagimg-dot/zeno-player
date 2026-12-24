pub const Player = @import("Player.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
