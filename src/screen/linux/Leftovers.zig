const std = @import("std");
const nanoui = @import("nanoui");

/// What closed windows leave behind. nanoui draws again after as many seconds
/// as a view asks for, also when the window has closed by then, and would use
/// what it has freed. It is kept here until all of that is over.
const Leftovers = @This();

const Surface = std.meta.Child(std.meta.Child(@FieldType(nanoui.Window, "surface")));

/// No view asks for more than a few seconds.
const patience = 30 * std.time.ms_per_s;

gpa: std.mem.Allocator,
/// The oldest first.
kept: std.ArrayList(*Surface) = .empty,

/// Once nothing is drawn any more.
pub fn deinit(l: *Leftovers) void {
    for (l.kept.items) |surface| surface.destroy();
    l.kept.deinit(l.gpa);
}

/// Of `window`, which is closing. `l` must stay where it is.
pub fn keep(l: *Leftovers, window: *nanoui.Window) void {
    const surface = window.surface orelse return;
    l.kept.append(l.gpa, surface) catch return; // nanoui frees it, as it would have.
    window.surface = null;
    nanoui.App.after(patience, l, dropOldest);
}

fn dropOldest(ctx: ?*anyopaque) callconv(.c) void {
    const l: *Leftovers = @ptrCast(@alignCast(ctx));
    l.kept.orderedRemove(0).destroy();
}

test "what a closed window leaves behind is kept, and freed in the end" {
    const Nothing = struct {
        fn draw(_: *u8, _: *nanoui.ui.Context) void {}
    };
    var ctx: u8 = 0;
    var app: nanoui.App = undefined;
    app.gpa = std.testing.allocator;
    app.flags.hidden = true;
    var window: nanoui.Window = undefined;
    window.app = &app;

    var l: Leftovers = .{ .gpa = std.testing.allocator };
    defer l.deinit();
    for (0..2) |_| {
        window.surface = try .create(&window, .init(&ctx, Nothing.draw), null);
        l.keep(&window);
        try std.testing.expectEqual(null, window.surface);
    }
    const second = l.kept.items[1];
    dropOldest(&l);
    try std.testing.expectEqual(second, l.kept.items[0]);
}
