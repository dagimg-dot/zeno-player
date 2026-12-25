const std = @import("std");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Blurred = @import("../Blurred.zig");
const Drops = @import("Drops.zig");
const Globals = @import("Globals.zig");
const KeepAwake = @import("KeepAwake.zig");
const Layer = @import("Layer.zig");
const Leftovers = @import("Leftovers.zig");
const Pointer = @import("Pointer.zig");
const RenderNodes = @import("RenderNodes.zig");
const protocol = @import("protocol.zig");
const Renderer = @import("Renderer.zig");
const Scrolling = @import("Scrolling.zig");
const Stats = @import("../Stats.zig");
const Trouble = @import("../Trouble.zig").Trouble;
const onMain = @import("../main_thread.zig").onMain;

const Backend = @This();

globals: Globals,
window: *nanoui.Window,
/// Set when there is no video: then `layer` and `renderer` are not to be used.
trouble: ?Trouble,
layer: Layer,
renderer: Renderer,
pointer: Pointer,
drops: Drops,
scrolling: Scrolling,
keep_awake: KeepAwake,
leftovers: Leftovers,

pub fn init(b: *Backend, gpa: std.mem.Allocator, io: std.Io, window: *nanoui.Window, client: mpv.Client) !void {
    b.window = window;
    try b.globals.init(window.app);
    b.trouble = b.startVideo(io, window, client);
    errdefer if (b.trouble == null) b.renderer.stop();

    b.pointer = .{ .window = window };
    b.keep_awake = .{ .window = window, .globals = &b.globals };
    b.leftovers = .{ .gpa = gpa };
    try b.drops.init(gpa, window);
    try b.scrolling.init(window.app);
}

pub fn deinit(b: *Backend) void {
    b.leftovers.deinit();
    b.drops.deinit();
    if (b.trouble == null) b.renderer.stop();
}

fn startVideo(b: *Backend, io: std.Io, window: *nanoui.Window, client: mpv.Client) ?Trouble {
    b.layer.init(io, &b.globals, window, &b.renderer) catch |e| {
        std.log.err("video: {t}", .{e});
        return .desktop;
    };
    b.renderer = .{
        .monitor = .{ .io = io },
        .client = client,
        .ready = onMain(&b.layer, Layer.present),
        .nodes = b.renderNodes(io),
        .offered = b.globals.offeredModifiers(),
    };
    b.renderer.start() catch |e| {
        std.log.err("video: {t}", .{e});
        return .graphics;
    };
    return null;
}

fn renderNodes(b: *const Backend, io: std.Io) RenderNodes {
    if (system.env.get("ZENO_RENDER_NODE")) |path| return .only(path);
    var root = std.Io.Dir.openDirAbsolute(io, "/", .{}) catch return .{};
    defer root.close(io);
    return .find(io, root, b.globals.main_device);
}

/// Makes `window` one that belongs to the player's: desktops keep such a one
/// above it, and those that tile their windows let it float.
pub fn adopt(b: *Backend, window: *nanoui.Window) void {
    const d = b.globals.display;
    d.request(window.toplevel, protocol.xdg_toplevel.set_parent, &.{.{ .object = b.window.toplevel }});
    d.flush();
}

/// `window`, the player's or its second, is closing.
pub fn closing(b: *Backend, window: *nanoui.Window) void {
    b.leftovers.keep(window);
}

pub fn move(b: *Backend, window: *nanoui.Window) void {
    _ = b;
    window.startMove();
}

pub fn titleBar(b: *const Backend) f32 {
    // nanoui's, with the line under it.
    return if (b.window.csd and !b.window.full_screen) 38 + 1 else 0;
}

pub fn videoAt(b: *Backend, wanted: nanoui.ui.Rect, moving: bool) nanoui.ui.Rect {
    return if (b.trouble == null) b.layer.videoAt(wanted, moving) else wanted;
}

pub fn showVideo(b: *Backend, at: nanoui.ui.Rect, blurred: ?Blurred) void {
    if (b.trouble == null) b.layer.showVideo(at, blurred);
}

pub fn hidePointer(b: *Backend, hidden: bool) void {
    b.pointer.hide(hidden);
}

pub fn keepAwake(b: *Backend, on: bool) void {
    b.keep_awake.set(on);
}

pub fn measure(b: *Backend) void {
    if (b.trouble != null) return;
    b.layer.measure();
    b.renderer.measure();
}

pub fn stats(b: *Backend) Stats {
    if (b.trouble != null) return .{};
    var out = b.layer.stats orelse Stats{};
    b.renderer.count(&out);
    return out;
}

test {
    _ = @import("Blur.zig");
    _ = @import("Drops.zig");
    _ = @import("Leftovers.zig");
    _ = @import("RenderNodes.zig");
    _ = @import("Renderer.zig");
    _ = @import("Scrolling.zig");
    _ = @import("Visibility.zig");
}
