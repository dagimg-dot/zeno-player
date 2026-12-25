//! nanoui's own connection to the compositor, by the names its Wayland
//! backend gives the types, to speak what nanoui doesn't. For the main thread.
const std = @import("std");
const nanoui = @import("nanoui");

pub const Display = std.meta.Child(std.meta.Child(@FieldType(nanoui.App, "display_conn")));
/// What draws a window, whose name nanoui gives for other systems only.
pub const Surface = std.meta.Child(std.meta.Child(@FieldType(nanoui.Window, "surface")));
pub const Handler = @FieldType(@FieldType(Display, "handlers").KV, "value");
pub const Event = std.meta.Child(@TypeOf(@as(*@FieldType(Display, "conn"), undefined).next()));

pub fn handler(comptime T: type, self: *T, comptime on: fn (self: *T, e: Event) void) Handler {
    return .{ .ctx = self, .event = struct {
        fn call(ctx: *anyopaque, _: *Display, e: Event) void {
            on(@ptrCast(@alignCast(ctx)), e);
        }
    }.call };
}
