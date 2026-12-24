pub const Client = @import("Client.zig");
pub const Drawing = @import("Drawing.zig");
pub const Event = @import("event.zig").Event;
pub const scaling = @import("options/scaling.zig");

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("options/adjustments.zig");
    _ = @import("options/subtitle_style.zig");
}
