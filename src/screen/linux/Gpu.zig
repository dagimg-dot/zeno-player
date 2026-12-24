const std = @import("std");
const c = @import("gpu");

/// OpenGL without a window: a context on the GPU's render node, and buffers
/// the compositor can show as they are. For one thread.
const Gpu = @This();

/// DRM_FORMAT_XRGB8888
pub const format: u32 = 0x34325258;
const modifier_invalid: u64 = 0x00ffffffffffffff;

pub const texture_2d = 0x0DE1;
pub const framebuffer = 0x8D40;
pub const color_attachment0 = 0x8CE0;
const texture_min_filter = 0x2801;
const texture_mag_filter = 0x2800;
const texture_wrap_s = 0x2802;
const texture_wrap_t = 0x2803;
const linear = 0x2601;
const clamp_to_edge = 0x812F;
const framebuffer_complete = 0x8CD5;
const gl_vendor_renderer = 0x1F01;

const Gl = struct {
    glGenTextures: *const fn (i32, *u32) callconv(.c) void,
    glDeleteTextures: *const fn (i32, *const u32) callconv(.c) void,
    glBindTexture: *const fn (u32, u32) callconv(.c) void,
    glTexParameteri: *const fn (u32, u32, i32) callconv(.c) void,
    glGenFramebuffers: *const fn (i32, *u32) callconv(.c) void,
    glDeleteFramebuffers: *const fn (i32, *const u32) callconv(.c) void,
    glBindFramebuffer: *const fn (u32, u32) callconv(.c) void,
    glFramebufferTexture2D: *const fn (u32, u32, u32, u32, i32) callconv(.c) void,
    glCheckFramebufferStatus: *const fn (u32) callconv(.c) u32,
    glEGLImageTargetTexture2DOES: *const fn (u32, ?*anyopaque) callconv(.c) void,
    glGetString: *const fn (u32) callconv(.c) ?[*:0]const u8,
    glFlush: *const fn () callconv(.c) void,
};

pub const Plane = struct { fd: i32 = -1, offset: u32 = 0, stride: u32 = 0 };

pub const Buffer = struct {
    width: u32,
    height: u32,
    fbo: u32,
    texture: u32,
    image: c.EGLImage,
    bo: *c.struct_gbm_bo,
    modifier: u64,
    planes: [4]Plane = @splat(.{}),
    plane_count: usize = 0,

    /// The compositor has its own references by now, or never will.
    pub fn closePlanes(b: *Buffer) void {
        for (&b.planes) |*p| {
            if (p.fd >= 0) _ = c.close(p.fd);
            p.fd = -1;
        }
    }
};

fd: i32,
device: *c.struct_gbm_device,
display: c.EGLDisplay,
context: c.EGLContext,
gl: Gl,
modifiers: [64]u64 = undefined,
modifier_count: usize = 0,

/// `offered`: the modifiers the compositor takes for `format`.
pub fn init(node: [*:0]const u8, offered: []const u64) !Gpu {
    const fd = c.open(node, c.O_RDWR | c.O_CLOEXEC);
    if (fd < 0) return error.NoRenderNode;
    errdefer _ = c.close(fd);
    const device = c.gbm_create_device(fd) orelse return error.NoGbmDevice;
    errdefer c.gbm_device_destroy(device);
    const display = c.eglGetPlatformDisplay(c.EGL_PLATFORM_GBM_KHR, device, null);
    if (display == null or c.eglInitialize(display, null, null) == 0) return error.NoEglDisplay;
    errdefer _ = c.eglTerminate(display);
    if (c.eglBindAPI(c.EGL_OPENGL_API) == 0) return error.NoOpenGl;
    const attribs = [_]c.EGLint{
        c.EGL_CONTEXT_MAJOR_VERSION,       3,
        c.EGL_CONTEXT_MINOR_VERSION,       3,
        c.EGL_CONTEXT_OPENGL_PROFILE_MASK, c.EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
        c.EGL_NONE,
    };
    const context = c.eglCreateContext(display, null, null, &attribs);
    if (context == null) return error.NoGlContext;
    if (c.eglMakeCurrent(display, null, null, context) == 0) return error.NoGlContext;

    var gpu: Gpu = .{ .fd = fd, .device = device, .display = display, .context = context, .gl = try load(Gl) };
    gpu.chooseModifiers(offered);
    std.log.info("video: {s}, {d} shared modifiers", .{ gpu.gl.glGetString(gl_vendor_renderer) orelse "?", gpu.modifier_count });
    return gpu;
}

/// As `init`, and sure to make buffers: a card may have OpenGL and still have
/// none the compositor takes.
pub fn initSure(node: [*:0]const u8, offered: []const u64) !Gpu {
    var gpu = try init(node, offered);
    errdefer gpu.deinit();
    var buffer = try gpu.createBuffer(64, 64);
    gpu.destroyBuffer(&buffer);
    return gpu;
}

/// The OpenGL functions `Functions` has a field for, by name. Wants a context.
pub fn load(comptime Functions: type) !Functions {
    var out: Functions = undefined;
    inline for (@typeInfo(Functions).@"struct".field_names) |name| {
        @field(out, name) = @ptrCast(c.eglGetProcAddress(name) orelse return error.MissingGlFunction);
    }
    return out;
}

/// The bound texture is read between its pixels, and not past its edges.
pub fn smoothTexture(g: *const Gpu) void {
    for ([_]u32{ texture_min_filter, texture_mag_filter }) |filter| g.gl.glTexParameteri(texture_2d, filter, linear);
    for ([_]u32{ texture_wrap_s, texture_wrap_t }) |wrap| g.gl.glTexParameteri(texture_2d, wrap, clamp_to_edge);
}

pub fn deinit(g: *Gpu) void {
    _ = c.eglMakeCurrent(g.display, null, null, null);
    _ = c.eglDestroyContext(g.display, g.context);
    _ = c.eglTerminate(g.display);
    c.gbm_device_destroy(g.device);
    _ = c.close(g.fd);
}

/// Keeps the modifiers this GPU can draw into and the compositor can show.
fn chooseModifiers(g: *Gpu, offered: []const u64) void {
    const query: c.PFNEGLQUERYDMABUFMODIFIERSEXTPROC = @ptrCast(c.eglGetProcAddress("eglQueryDmaBufModifiersEXT"));
    var mods: [64]u64 = undefined;
    var external: [64]c.EGLBoolean = undefined;
    var n: c.EGLint = 0;
    if ((query orelse return)(g.display, @bitCast(format), mods.len, @ptrCast(&mods), &external, &n) == 0) return;
    for (mods[0..@intCast(n)], external[0..@intCast(n)]) |m, ext| {
        if (ext != 0 or std.mem.indexOfScalar(u64, offered, m) == null) continue;
        g.modifiers[g.modifier_count] = m;
        g.modifier_count += 1;
    }
}

pub fn createBuffer(g: *Gpu, width: u32, height: u32) !Buffer {
    const bo = (if (g.modifier_count > 0)
        c.gbm_bo_create_with_modifiers2(g.device, width, height, format, @ptrCast(&g.modifiers), @intCast(g.modifier_count), c.GBM_BO_USE_RENDERING)
    else
        c.gbm_bo_create(g.device, width, height, format, c.GBM_BO_USE_RENDERING | c.GBM_BO_USE_LINEAR)) orelse return error.NoVideoBuffer;
    errdefer c.gbm_bo_destroy(bo);

    const image = c.eglCreateImage(g.display, null, c.EGL_NATIVE_PIXMAP_KHR, @ptrCast(bo), null);
    if (image == null) return error.NoVideoImage;
    errdefer _ = c.eglDestroyImage(g.display, image);

    var b: Buffer = .{ .width = width, .height = height, .fbo = 0, .texture = 0, .image = image, .bo = bo, .modifier = c.gbm_bo_get_modifier(bo) };
    g.gl.glGenTextures(1, &b.texture);
    g.gl.glBindTexture(texture_2d, b.texture);
    g.gl.glEGLImageTargetTexture2DOES(texture_2d, image);
    g.smoothTexture();
    g.gl.glGenFramebuffers(1, &b.fbo);
    g.gl.glBindFramebuffer(framebuffer, b.fbo);
    g.gl.glFramebufferTexture2D(framebuffer, color_attachment0, texture_2d, b.texture, 0);
    const status = g.gl.glCheckFramebufferStatus(framebuffer);
    g.gl.glBindFramebuffer(framebuffer, 0);
    errdefer {
        g.gl.glDeleteFramebuffers(1, &b.fbo);
        g.gl.glDeleteTextures(1, &b.texture);
        b.closePlanes();
    }
    if (status != framebuffer_complete) return error.IncompleteFramebuffer;

    b.plane_count = @intCast(c.gbm_bo_get_plane_count(bo));
    if (b.plane_count == 0 or b.plane_count > b.planes.len) return error.UnsupportedPlanes;
    for (b.planes[0..b.plane_count], 0..) |*p, i| {
        const n: c_int = @intCast(i);
        p.* = .{ .fd = c.gbm_bo_get_fd_for_plane(bo, n), .offset = c.gbm_bo_get_offset(bo, n), .stride = c.gbm_bo_get_stride_for_plane(bo, n) };
        if (p.fd < 0) return error.NoBufferFd;
    }
    return b;
}

pub fn destroyBuffer(g: *Gpu, b: *Buffer) void {
    g.gl.glDeleteFramebuffers(1, &b.fbo);
    g.gl.glDeleteTextures(1, &b.texture);
    _ = c.eglDestroyImage(g.display, b.image);
    b.closePlanes();
    c.gbm_bo_destroy(b.bo);
}

pub fn procAddress(_: ?*anyopaque, name: [*:0]const u8) callconv(.c) ?*anyopaque {
    return @ptrCast(@constCast(c.eglGetProcAddress(name)));
}
