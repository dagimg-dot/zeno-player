const builtin = @import("builtin");

pub const Blurred = @import("Blurred.zig");
pub const Dialog = @import("Dialog.zig");
pub const Screen = @import("Screen.zig");
pub const Stats = @import("Stats.zig");
pub const Trouble = @import("Trouble.zig").Trouble;
pub const onMain = @import("main_thread.zig").onMain;

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("dummy/Backend.zig");
    if (builtin.os.tag == .linux) _ = @import("linux/Backend.zig");
}
