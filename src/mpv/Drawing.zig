const std = @import("std");
const c = @import("c.zig");
const core = @import("zeno-core");
const Client = @import("Client.zig");

/// A client's picture, drawn where it is wanted: by the GPU through OpenGL,
/// or by the CPU into memory. For one thread, and gone before its client.
const Drawing = @This();

context: *c.RenderContext,
client: Client,

pub const Framebuffer = struct { id: u32, width: u32, height: u32 };

pub const Pixels = struct {
    width: u32,
    height: u32,
    /// Blue, green, red and an opaque alpha for each, rows unpadded.
    bytes: []align(64) u8,

    pub fn stride(p: Pixels) usize {
        return @as(usize, p.width) * 4;
    }
};

pub const ProcAddress = c.GetProcAddress;

/// Wants an OpenGL context that is current, here and for every call after.
/// `render_node` is the open file of its card, where pictures decoded by the
/// card then stay.
pub fn openGl(client: Client, address: ProcAddress, render_node: c_int) error{NoMpvRenderer}!Drawing {
    const start: c.OpenGlInit = .{ .get_proc_address = address };
    const on: c_int = 1;
    const display: c.DrmDisplay = .{ .render_node = render_node };
    return create(client, &.{
        .{ .kind = .api_type, .data = "opengl" },
        .{ .kind = .opengl_init, .data = &start },
        .{ .kind = .advanced_control, .data = &on },
        .{ .kind = .drm_display, .data = &display },
        .{ .kind = .end },
    });
}

pub fn software(client: Client) error{NoMpvRenderer}!Drawing {
    return create(client, &.{
        .{ .kind = .api_type, .data = "sw" },
        .{ .kind = .end },
    });
}

fn create(client: Client, params: [*]const c.RenderParam) error{NoMpvRenderer}!Drawing {
    var context: ?*c.RenderContext = null;
    if (c.mpv_render_context_create(&context, client.handle, params) < 0) return error.NoMpvRenderer;
    return .{ .context = context.?, .client = client };
}

pub fn deinit(d: Drawing) void {
    c.mpv_render_context_free(d.context);
}

/// `ready` is called on any thread when `due` is to be asked. It must not
/// call the client itself.
pub fn listen(d: Drawing, ready: core.Callback) void {
    c.mpv_render_context_set_update_callback(d.context, ready.call, ready.ctx);
}

pub fn due(d: Drawing) bool {
    return c.mpv_render_context_update(d.context) & c.update_frame != 0;
}

/// Whether the picture due is one not drawn before.
pub fn hasNew(d: Drawing) bool {
    const info = d.next() orelse return false;
    return !info.flags.redrawn;
}

/// How many seconds before its time the picture due would be seen now.
pub fn early(d: Drawing) f64 {
    const info = d.next() orelse return 0;
    if (info.flags.redrawn or info.target_time == 0) return 0;
    return secondsUntil(info.target_time, c.mpv_get_time_us(d.client.handle));
}

/// `target` is in microseconds by mpv's manual, but in nanoseconds since mpv
/// counts in those itself (seen in 0.42). Only one of them can be near `now`.
fn secondsUntil(target: i64, now: i64) f64 {
    const left = if (target - now < std.time.us_per_s) target - now else @divTrunc(target - now * std.time.ns_per_us, std.time.ns_per_us);
    return @max(0, @as(f64, @floatFromInt(left)) / std.time.us_per_s);
}

test "a picture's time is understood in either unit mpv gives it in" {
    const now = 9_000_000;
    try std.testing.expectEqual(0.04, secondsUntil(now + 40_000, now));
    try std.testing.expectEqual(0.04, secondsUntil((now + 40_000) * std.time.ns_per_us, now));
    try std.testing.expectEqual(0, secondsUntil(now - 5, now));
    try std.testing.expectEqual(0, secondsUntil((now - 5) * std.time.ns_per_us, now));
}

fn next(d: Drawing) ?c.FrameInfo {
    var info: c.FrameInfo = undefined;
    if (c.mpv_render_context_get_info(d.context, .{ .kind = .next_frame_info, .data = &info }) < 0) return null;
    return if (info.flags.present) info else null;
}

/// The picture due, or the last one again. mpv has it drawn ahead of its time
/// (see `early`), and doesn't wait for that here.
pub fn draw(d: Drawing, into: Framebuffer) void {
    const target: c.Framebuffer = .{ .fbo = @intCast(into.id), .width = @intCast(into.width), .height = @intCast(into.height) };
    const wait: c_int = 0;
    _ = d.render(&.{
        .{ .kind = .opengl_fbo, .data = &target },
        .{ .kind = .block_for_target_time, .data = &wait },
        .{ .kind = .end },
    });
}

/// Counts the picture as shown, so that playback goes on, and draws nothing.
pub fn skip(d: Drawing) void {
    const target: c.Framebuffer = .{};
    const on: c_int = 1;
    _ = d.render(&.{
        .{ .kind = .opengl_fbo, .data = &target },
        .{ .kind = .skip_rendering, .data = &on },
        .{ .kind = .end },
    });
}

/// False when mpv has no picture to give.
pub fn drawPixels(d: Drawing, into: Pixels) bool {
    const size = [2]c_int{ @intCast(into.width), @intCast(into.height) };
    const stride = into.stride();
    const wait: c_int = 0;
    if (!d.render(&.{
        .{ .kind = .software_size, .data = &size },
        .{ .kind = .software_format, .data = "bgr0" },
        .{ .kind = .software_stride, .data = &stride },
        .{ .kind = .software_pointer, .data = into.bytes.ptr },
        .{ .kind = .block_for_target_time, .data = &wait },
        .{ .kind = .end },
    })) return false;

    // mpv leaves the fourth byte undefined.
    for (std.mem.bytesAsSlice([4]u8, into.bytes)) |*pixel| pixel[3] = 255;
    return true;
}

fn render(d: Drawing, params: [*]const c.RenderParam) bool {
    return c.mpv_render_context_render(d.context, params) >= 0;
}
