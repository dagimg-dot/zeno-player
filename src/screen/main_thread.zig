const core = @import("zeno-core");
const nanoui = @import("nanoui");

/// A callback for any thread to call, which has `method` run on the main one
/// a little later.
pub fn onMain(target: anytype, comptime method: fn (@TypeOf(target)) void) core.Callback {
    return .{ .ctx = @ptrCast(target), .call = struct {
        fn call(ctx: ?*anyopaque) callconv(.c) void {
            const later: core.Callback = .of(@as(@TypeOf(target), @ptrCast(@alignCast(ctx.?))), method);
            _ = nanoui.App.onMain(later.ctx, later.call);
        }
    }.call };
}
