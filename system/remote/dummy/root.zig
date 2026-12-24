const Remote = @import("../root.zig").Remote;

pub const Link = struct {
    pub fn init() error{Unsupported}!Link {
        return error.Unsupported;
    }

    pub fn deinit(_: *Link) void {}

    pub fn wake(_: *Link) void {}

    pub fn serve(_: *Link, _: *Remote) error{Unsupported}!void {
        return error.Unsupported;
    }
};
