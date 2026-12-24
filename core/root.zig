pub const m3u = @import("files/m3u.zig");
pub const media = @import("files/media.zig");
pub const natural = @import("files/natural.zig");
pub const uri = @import("files/uri.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
