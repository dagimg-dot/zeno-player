pub const clock = @import("clock.zig");
pub const env = @import("env.zig");
pub const errand = @import("errand.zig");
pub const folders = @import("folders/root.zig");
pub const fonts = @import("fonts/root.zig");
pub const history = @import("history.zig");
pub const media_files = @import("media_files.zig");
pub const picker = @import("picker/root.zig");
pub const power = @import("power/root.zig");
pub const Remote = @import("remote/root.zig").Remote;
pub const Search = @import("Search.zig");
pub const settings = @import("settings.zig");
pub const subtitles = @import("subtitles.zig");

pub const Folders = folders.Folders;
pub const Errand = errand.Errand;
pub const Monitor = @import("Monitor.zig");
/// For the tests of every layer.
pub const TestDrive = @import("TestDrive.zig");

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("replace.zig");
}
