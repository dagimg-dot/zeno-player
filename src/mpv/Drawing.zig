const std = @import("std");
const c = @import("c.zig");
const core = @import("zeno-core");
const Client = @import("Client.zig");

/// A client's picture, drawn where it is wanted: by the GPU through OpenGL,
/// or by the CPU into memory. For one thread, and gone before its client.
const Drawing = @This();

context: *c.RenderContext,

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
    return .{ .context = context.? };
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
    var info: c.FrameInfo = undefined;
    if (c.mpv_render_context_get_info(d.context, .{ .kind = .next_frame_info, .data = &info }) < 0) return false;
    return info.flags.present and !info.flags.redrawn;
}

pub fn draw(d: Drawing, into: Framebuffer) void {
    const target: c.Framebuffer = .{ .fbo = @intCast(into.id), .width = @intCast(into.width), .height = @intCast(into.height) };
    _ = d.render(&.{
        .{ .kind = .opengl_fbo, .data = &target },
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
